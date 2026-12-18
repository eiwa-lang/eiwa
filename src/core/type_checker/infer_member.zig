const std = @import("std");
const compat = @import("../compat.zig");
const ArrayList = compat.ArrayList;
const ast = @import("../ast.zig");
const core = @import("core.zig");
const type_system = @import("../type_system.zig");
const infer_call_mod = @import("infer_call.zig");
const infer_decl_mod = @import("infer_decl.zig");
const infer_expr_mod = @import("infer_expr.zig");

const ASTNode = core.ASTNode;
const TypeChecker = core.TypeChecker;
const Scope = core.Scope;
const EiwaType = core.EiwaType;
const isNullable = core.isNullable;
const extractBaseType = core.extractBaseType;

// Substitute contract generic params (e.g. T) with concrete type args
// throughout a resolved type, for member access on Awaitable<Int>-style types.
fn substituteGenericParams(self: *TypeChecker, t: *const EiwaType, params: []const []const u8, args: []const *const EiwaType) anyerror!*const EiwaType {
    switch (t.*) {
        .Custom => |n| {
            for (params, 0..) |p, i| {
                if (std.mem.eql(u8, n, p)) return args[i];
            }
            return t;
        },
        .GenericInstance => |gi| {
            var new_args = try self.allocator.alloc(*const EiwaType, gi.type_args.len);
            for (gi.type_args, 0..) |a, i| {
                new_args[i] = try substituteGenericParams(self, a, params, args);
            }
            const out = try self.allocator.create(EiwaType);
            out.* = .{ .GenericInstance = .{ .base_name = gi.base_name, .type_args = new_args } };
            return out;
        },
        .Function => |f| {
            var new_params = try self.allocator.alloc(*const EiwaType, f.params.len);
            for (f.params, 0..) |p, i| {
                new_params[i] = try substituteGenericParams(self, p, params, args);
            }
            const out = try self.allocator.create(EiwaType);
            out.* = .{ .Function = .{
                .params = new_params,
                .return_type = try substituteGenericParams(self, f.return_type, params, args),
                .receiver = if (f.receiver) |r| try substituteGenericParams(self, r, params, args) else null,
                .c_name = f.c_name,
            } };
            return out;
        },
        .Union => |u| {
            const out = try self.allocator.create(EiwaType);
            out.* = .{ .Union = .{
                .left = try substituteGenericParams(self, u.left, params, args),
                .right = try substituteGenericParams(self, u.right, params, args),
            } };
            return out;
        },
        .Array => |elem| {
            const out = try self.allocator.create(EiwaType);
            out.* = .{ .Array = try substituteGenericParams(self, elem, params, args) };
            return out;
        },
        .Pointer => |elem| {
            const out = try self.allocator.create(EiwaType);
            out.* = .{ .Pointer = try substituteGenericParams(self, elem, params, args) };
            return out;
        },
        else => return t,
    }
}

// Member lookup on a generic contract instance (e.g. `x.await()` where
// `x: Awaitable<Int>`): resolves the contract method signature and
// substitutes the contract's generic params with the instance's type args.
fn inferContractMember(self: *TypeChecker, base_name: []const u8, type_args: []const *const EiwaType, member_name: []const u8) ?*const EiwaType {
    const contract_node = self.contracts_ast.get(base_name) orelse return null;
    const cd = contract_node.data.contract_decl;
    for (cd.methods) |method| {
        if (method.data == .fun_decl and std.mem.eql(u8, method.data.fun_decl.name, member_name)) {
            if (method.data.fun_decl.type_ref) |tr| {
                const resolved = self.resolveTypeRef(tr) catch return null;
                return substituteGenericParams(self, resolved, cd.generic_params, type_args) catch null;
            } else {
                const void_type = self.allocator.create(EiwaType) catch return null;
                void_type.* = .Void;
                return void_type;
            }
        }
    }
    return null;
}

fn unionMethodType(self: *TypeChecker, union_node: *ASTNode, name: []const u8) anyerror!?*const EiwaType {
    for (union_node.data.union_decl.methods) |method| {
        if (method.data == .fun_decl and std.mem.eql(u8, method.data.fun_decl.name, name)) {
            if (method.resolved_type) |rt| return rt;
            if (method.data.fun_decl.type_ref) |tr| return try self.resolveTypeRef(tr);
            return null;
        }
    }
    return null;
}

fn inferGetExprForSingleType(self: *TypeChecker, target_type: *const EiwaType, member_name: []const u8) ?*const EiwaType {
    const base_type = extractBaseType(target_type);
    var name_opt: ?[]const u8 = null;

    switch (base_type.*) {
        .Custom => |n| name_opt = n,
        .GenericInstance => |gi| {
            const actual_gi_base = self.alias_map.get(gi.base_name) orelse gi.base_name;
            var mangled = ArrayList(u8).init(self.allocator);
            mangled.appendSlice(actual_gi_base) catch return null;
            mangled.appendSlice("_") catch return null;
            for (gi.type_args, 0..) |t_arg, idx| {
                if (idx > 0) mangled.appendSlice("_") catch return null;
                t_arg.formatSafe(mangled.writer()) catch return null;
            }
            name_opt = mangled.toOwnedSlice() catch return null;
        },
        else => {},
    }
    if (name_opt == null) return null;
    const lookup = self.alias_map.get(name_opt.?) orelse name_opt.?;
    const actual_name = lookup;
    var method_needs_fallback = false;
    var class_node_opt = self.classes_ast.get(actual_name);
    if (class_node_opt == null and self.registry != null) {
        var mod_it = self.registry.?.modules.iterator();
        while (mod_it.next()) |entry| {
            const mod_actual = entry.value_ptr.checker.alias_map.get(actual_name) orelse actual_name;
            if (entry.value_ptr.checker.classes_ast.get(mod_actual)) |bn| {
                class_node_opt = bn;
                break;
            }
        }
    }
    if (class_node_opt) |cn| {
        const c = cn.data.type_decl;
        for (c.primary_constructor) |prop| {
            if (std.mem.eql(u8, prop.name, member_name)) {
                return prop.resolved_type orelse (self.resolveTypeRef(prop.type_ref) catch null);
            }
        }
        for (c.body_fields) |prop| {
            if (std.mem.eql(u8, prop.name, member_name)) {
                return prop.resolved_type orelse (self.resolveTypeRef(prop.type_ref) catch null);
            }
        }
        // A same-named method without a usable return yet (expr body whose
        // defining module validates after this use) must NOT fabricate Void:
        // fall through to the contract signatures below, which carry
        // declared returns. Void remains only the last resort.
        for (c.methods) |method| {
            if (method.data == .fun_decl and std.mem.eql(u8, method.data.fun_decl.name, member_name)) {
                if (method.data.fun_decl.type_ref) |tr| {
                    return self.resolveTypeRef(tr) catch null;
                } else if (method.data.fun_decl.is_expr_body) {
                    if (method.data.fun_decl.body.resolved_type) |rt| return rt;
                }
                method_needs_fallback = true;
                break;
            }
        }
        for (c.contracts) |contract_name| {
            const actual_contract = self.alias_map.get(contract_name) orelse contract_name;
            if (self.contracts_ast.get(actual_contract)) |contract_node| {
                for (contract_node.data.contract_decl.methods) |method| {
                    if (method.data == .fun_decl and std.mem.eql(u8, method.data.fun_decl.name, member_name)) {
                        if (method.data.fun_decl.type_ref) |tr| {
                            return self.resolveTypeRef(tr) catch null;
                        } else {
                            const void_type = self.allocator.create(EiwaType) catch return null;
                            void_type.* = .Void;
                            return void_type;
                        }
                    }
                }
            } else if (self.classes_ast.get(actual_contract)) |super_node| {
                const sc = super_node.data.type_decl;
                for (sc.primary_constructor) |prop| {
                    if (std.mem.eql(u8, prop.name, member_name)) {
                        return prop.resolved_type orelse (self.resolveTypeRef(prop.type_ref) catch null);
                    }
                }
                for (sc.body_fields) |prop| {
                    if (std.mem.eql(u8, prop.name, member_name)) {
                        return prop.resolved_type orelse (self.resolveTypeRef(prop.type_ref) catch null);
                    }
                }
                for (sc.methods) |method| {
                    if (method.data == .fun_decl and std.mem.eql(u8, method.data.fun_decl.name, member_name)) {
                        if (method.data.fun_decl.type_ref) |tr| {
                            return self.resolveTypeRef(tr) catch null;
                        } else if (method.data.fun_decl.is_expr_body) {
                            if (method.data.fun_decl.body.resolved_type) |rt| return rt;
                        }
                        method_needs_fallback = true;
                        break;
                    }
                }
            }
        }
    }
    if (method_needs_fallback) {
        const void_type = self.allocator.create(EiwaType) catch return null;
        void_type.* = .Void;
        return void_type;
    }
    return null;
}

pub fn inferGetExpr(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    var g = &node.data.get_expr;

    // Check if it's a lib method call (e.g. C.printf or NativeMemory.pointerToString)
    if (g.object.data == .identifier) {
        const raw_name = g.object.data.identifier.name;
        const actual_obj_name = self.alias_map.get(raw_name) orelse raw_name;
        const full_name1 = try std.fmt.allocPrint(self.allocator, "{s}.{s}", .{ raw_name, g.name });
        const full_name2 = try std.fmt.allocPrint(self.allocator, "{s}.{s}", .{ actual_obj_name, g.name });
        const found_var = scope.lookupVariable(full_name1) orelse scope.lookupVariable(full_name2);
        const found_funcs = scope.lookupFunctions(full_name1) orelse scope.lookupFunctions(full_name2);

        if (found_var) |found_type| {
            t.* = found_type.*;
            node.resolved_type = found_type;

            const obj_t = try self.allocator.create(EiwaType);
            obj_t.* = .{ .Custom = raw_name };
            g.object.resolved_type = obj_t;

            return;
        } else if (found_funcs) |overloads| {
            if (overloads.len > 0) {
                const found_type = overloads[0];
                t.* = found_type.*;
                node.resolved_type = found_type;

                const obj_t = try self.allocator.create(EiwaType);
                obj_t.* = .{ .Custom = raw_name };
                g.object.resolved_type = obj_t;

                return;
            }
        }
    }

    // Qualified skill member access (e.g. MouseInput.click()) inside a composing type.
    // Rewrites to the shadowed method "{Skill}_{member}" on the current type.
    if (g.object.data == .identifier) {
        const skill_src = g.object.data.identifier.name;
        const skill_actual = self.alias_map.get(skill_src) orelse skill_src;
        if (self.skills_ast.contains(skill_actual)) {
            if (self.current_type_c_name) |type_c_name| {
                if (self.skills_ast.get(skill_actual)) |sn| {
                    const qualified = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ sn.data.skill_decl.name, g.name });
                    g.name = qualified;
                    const obj_t = try self.allocator.create(EiwaType);
                    obj_t.* = .{ .Custom = type_c_name };
                    g.object.resolved_type = obj_t;
                    const this_t = try self.allocator.create(EiwaType);
                    this_t.* = .{ .Custom = type_c_name };
                    g.object.data = .{ .identifier = .{ .name = "this", .resolved_c_name = null } };
                    g.object.resolved_type = this_t;
                }
            } else {
                self.reportError(node.line, node.column, "TypeError: Qualified skill access '{s}.{s}' is only allowed inside a type that composes the skill.", .{ skill_src, g.name });
                return error.TypeError;
            }
        }
    }

    const obj_type = try self.inferNode(g.object, scope);
    var prop_type: ?*const EiwaType = null;
    var is_static = false;

    var object_class_name: ?[]const u8 = null;
    if (g.object.data == .identifier) {
        const class_name = g.object.data.identifier.name;
        const actual_class_name = self.alias_map.get(class_name) orelse class_name;
        if (self.objects_ast.get(actual_class_name)) |obj_node| {
            const obj = obj_node.data.object_decl;
            for (obj.members) |m| {
                if ((m.data == .var_decl and std.mem.eql(u8, m.data.var_decl.name, g.name)) or
                    (m.data == .fun_decl and std.mem.eql(u8, m.data.fun_decl.name, g.name)))
                {
                    object_class_name = actual_class_name;
                    break;
                }
            }
        }
    }

    if (object_class_name) |actual_class_name| {
        is_static = true;
        if (g.object.data == .identifier) {
            g.object.data.identifier.resolved_c_name = actual_class_name;
        }
        const obj_node = self.objects_ast.get(actual_class_name).?;
        const obj = obj_node.data.object_decl;
        for (obj.members) |member| {
            if (member.data == .var_decl and std.mem.eql(u8, member.data.var_decl.name, g.name)) {
                if (member.resolved_type == null) {
                    _ = try self.inferNode(member, scope);
                }
                prop_type = member.resolved_type;
                break;
            } else if (member.data == .fun_decl and std.mem.eql(u8, member.data.fun_decl.name, g.name)) {
                if (member.resolved_type == null or (member.resolved_type.?.* == .Function and member.resolved_type.?.Function.return_type.* == .Unknown and self.pass != .declaration)) {
                    _ = try self.inferNode(member, scope);
                }
                prop_type = member.resolved_type;
                break;
            }
        }
        if (prop_type == null) {
            self.reportError(node.line, node.column, "TypeError: Static member '{s}' not found in object '{s}'.", .{ g.name, actual_class_name });
            return error.TypeError;
        }
    } else if (g.object.data == .identifier) {
        const class_name = g.object.data.identifier.name;
        const actual_class_name = self.alias_map.get(class_name) orelse class_name;
        if (self.enums_ast.contains(actual_class_name)) {
            is_static = true;
            g.object.data.identifier.resolved_c_name = actual_class_name;
            const enum_node = self.enums_ast.get(actual_class_name).?;
            const ed = enum_node.data.enum_decl;
            if (std.mem.eql(u8, g.name, "values") or std.mem.eql(u8, g.name, "list")) {
                const fn_type = try self.allocator.create(EiwaType);
                const elem_ref = try self.allocator.create(ast.ASTTypeRef);
                elem_ref.* = .{ .name = actual_class_name, .generic_args = &.{}, .is_array = false, .is_nullable = false };
                const list_ref = try self.allocator.create(ast.ASTTypeRef);
                list_ref.* = .{
                    .name = "List",
                    .generic_args = try self.allocator.dupe(*const ast.ASTTypeRef, &.{elem_ref}),
                    .is_array = false,
                    .is_nullable = false,
                };
                const ret_type = try self.resolveTypeRef(list_ref);
                fn_type.* = .{ .Function = .{
                    .params = &.{},
                    .return_type = ret_type,
                    .c_name = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ actual_class_name, g.name }),
                } };
                prop_type = fn_type;
            } else if (std.mem.eql(u8, g.name, "byName")) {
                const fn_type = try self.allocator.create(EiwaType);
                const elem_type = try self.allocator.create(EiwaType);
                elem_type.* = .{ .Custom = actual_class_name };
                const null_type = try self.allocator.create(EiwaType);
                null_type.* = .Null;
                const ret_type = try self.allocator.create(EiwaType);
                ret_type.* = .{ .Union = .{
                    .left = elem_type,
                    .right = null_type,
                } };
                const param_type = try self.allocator.create(EiwaType);
                param_type.* = .String;
                fn_type.* = .{ .Function = .{
                    .params = try self.allocator.dupe(*const EiwaType, &.{param_type}),
                    .return_type = ret_type,
                    .c_name = try std.fmt.allocPrint(self.allocator, "{s}_byName", .{actual_class_name}),
                } };
                prop_type = fn_type;
            } else if (std.mem.eql(u8, g.name, "byOrdinal")) {
                const fn_type = try self.allocator.create(EiwaType);
                const elem_type = try self.allocator.create(EiwaType);
                elem_type.* = .{ .Custom = actual_class_name };
                const null_type = try self.allocator.create(EiwaType);
                null_type.* = .Null;
                const ret_type = try self.allocator.create(EiwaType);
                ret_type.* = .{ .Union = .{
                    .left = elem_type,
                    .right = null_type,
                } };
                const param_type = try self.allocator.create(EiwaType);
                param_type.* = .Int;
                fn_type.* = .{ .Function = .{
                    .params = try self.allocator.dupe(*const EiwaType, &.{param_type}),
                    .return_type = ret_type,
                    .c_name = try std.fmt.allocPrint(self.allocator, "{s}_byOrdinal", .{actual_class_name}),
                } };
                prop_type = fn_type;
            } else if (std.mem.eql(u8, g.name, "byValue")) {
                const vt_ref = ed.value_type orelse {
                    self.reportError(node.line, node.column, "TypeError: Enum '{s}' has no value type; byValue is unavailable.", .{class_name});
                    return error.TypeError;
                };
                const value_type = try self.resolveTypeRef(vt_ref);
                if (type_system.enumScalarKind(value_type.*) == null) {
                    self.reportError(node.line, node.column, "TypeError: Enum '{s}' byValue is only available for scalar value types (Int, String, Bool, Double).", .{class_name});
                    return error.TypeError;
                }
                const fn_type = try self.allocator.create(EiwaType);
                const elem_type = try self.allocator.create(EiwaType);
                elem_type.* = .{ .Custom = actual_class_name };
                const null_type = try self.allocator.create(EiwaType);
                null_type.* = .Null;
                const ret_type = try self.allocator.create(EiwaType);
                ret_type.* = .{ .Union = .{
                    .left = elem_type,
                    .right = null_type,
                } };
                fn_type.* = .{ .Function = .{
                    .params = try self.allocator.dupe(*const EiwaType, &.{value_type}),
                    .return_type = ret_type,
                    .c_name = try std.fmt.allocPrint(self.allocator, "{s}_byValue", .{actual_class_name}),
                } };
                prop_type = fn_type;
            } else {
                var found_variant = false;
                for (ed.variants) |variant| {
                    if (std.mem.eql(u8, variant.name, g.name)) {
                        found_variant = true;
                        const variant_type = try self.allocator.create(EiwaType);
                        variant_type.* = .{ .Custom = actual_class_name };
                        prop_type = variant_type;
                        break;
                    }
                }
                if (!found_variant) {
                    self.reportError(node.line, node.column, "TypeError: Variant '{s}' not found in enum '{s}'.", .{ g.name, class_name });
                    return error.TypeError;
                }
            }
        }
    }

    if (!is_static) {
        if (isNullable(obj_type) and !g.is_safe) {
            if (g.object.data == .identifier) {
                const recv_name = g.object.data.identifier.name;
                if (scope.lookupVariableSymbol(recv_name)) |vs| {
                    if (vs.is_mut) {
                        self.reportError(node.line, node.column, "TypeError: Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver of type {f}. Note: '{s}' is a var and smartcast narrows vals only", .{ obj_type.*, recv_name });
                        return error.TypeError;
                    }
                }
            }
            self.reportError(node.line, node.column, "TypeError: Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver of type {f}.", .{obj_type.*});
            return error.TypeError;
        }
    }
    const base_type = extractBaseType(obj_type);

    if (base_type.* == .GenericInstance) {
        const gi = base_type.GenericInstance;
        if (self.contracts_ast.contains(gi.base_name)) {
            if (inferContractMember(self, gi.base_name, gi.type_args, g.name)) |rt| {
                t.* = rt.*;
                return;
            }
        }
        const resolved = inferGetExprForSingleType(self, base_type, g.name);
        if (resolved) |rt| {
            t.* = rt.*;
            return;
        }
    }

    var lookup_name: ?[]const u8 = null;
    var base_name: ?[]const u8 = null;
    switch (base_type.*) {
        .Custom => |n| base_name = n,
        .GenericInstance => |gi| {
            const actual_gi_base = self.alias_map.get(gi.base_name) orelse gi.base_name;
            var mangled = ArrayList(u8).init(self.allocator);
            try mangled.appendSlice(actual_gi_base);
            try mangled.appendSlice("_");
            for (gi.type_args, 0..) |t_arg, i| {
                if (i > 0) try mangled.appendSlice("_");
                try t_arg.formatSafe(mangled.writer());
            }
            base_name = try mangled.toOwnedSlice();
        },
        .Int => base_name = "core_Int",
        .Double => base_name = "core_Double",
        .String => base_name = "core_String",
        .Bool => base_name = "core_Bool",
        .Pointer => base_name = "core_Pointer",
        else => {},
    }

    if (base_name) |bn| {
        lookup_name = self.alias_map.get(bn) orelse bn;
    }

    if (lookup_name) |name| {
        var actual_name = name;
        if (!self.classes_ast.contains(actual_name) and std.mem.indexOf(u8, actual_name, " | ") != null) {
            var buf = ArrayList(u8).init(self.allocator);
            var it = std.mem.splitSequence(u8, actual_name, " | ");
            var idx: usize = 0;
            while (it.next()) |part| : (idx += 1) {
                if (idx > 0) try buf.appendSlice("_or_");
                try buf.appendSlice(part);
            }
            actual_name = try buf.toOwnedSlice();
        }
        var class_node_opt = self.classes_ast.get(actual_name);
        if (class_node_opt == null and self.registry != null) {
            var mod_it = self.registry.?.modules.iterator();
            while (mod_it.next()) |entry| {
                const mod_actual = entry.value_ptr.checker.alias_map.get(actual_name) orelse actual_name;
                if (entry.value_ptr.checker.classes_ast.get(mod_actual)) |bn| {
                    class_node_opt = bn;
                    break;
                }
            }
        }
        if (class_node_opt == null and base_type.* == .GenericInstance) {
            const gi_base = self.alias_map.get(base_type.GenericInstance.base_name) orelse base_type.GenericInstance.base_name;
            class_node_opt = self.classes_ast.get(gi_base);
            if (class_node_opt == null and self.registry != null) {
                var mod_it = self.registry.?.modules.iterator();
                while (mod_it.next()) |entry| {
                    const mod_actual = entry.value_ptr.checker.alias_map.get(gi_base) orelse gi_base;
                    if (entry.value_ptr.checker.classes_ast.get(mod_actual)) |bn| {
                        class_node_opt = bn;
                        break;
                    }
                }
            }
        }
        if (self.enums_ast.get(actual_name)) |enum_node| {
            const ed_value_type = enum_node.data.enum_decl.value_type;
            if (std.mem.eql(u8, g.name, "value")) {
                const vt_ref = ed_value_type orelse {
                    self.reportError(node.line, node.column, "TypeError: Enum '{s}' has no value type; declare 'enum {s}: T' to use .value.", .{ actual_name, enum_node.data.enum_decl.name });
                    return error.TypeError;
                };
                prop_type = try self.resolveTypeRef(vt_ref);
            } else if (std.mem.eql(u8, g.name, "ordinal")) {
                const int_t = try self.allocator.create(EiwaType);
                int_t.* = .Int;
                prop_type = int_t;
            } else if (std.mem.eql(u8, g.name, "name")) {
                const str_t = try self.allocator.create(EiwaType);
                str_t.* = .String;
                prop_type = str_t;
            } else if (std.mem.eql(u8, g.name, "toString")) {
                const fn_t = try self.allocator.create(EiwaType);
                const str_t = try self.allocator.create(EiwaType);
                str_t.* = .String;
                fn_t.* = .{ .Function = .{
                    .params = &.{},
                    .return_type = str_t,
                    .c_name = try std.fmt.allocPrint(self.allocator, "{s}_toString", .{actual_name}),
                } };
                prop_type = fn_t;
            } else if (std.mem.eql(u8, g.name, "hashCode")) {
                const fn_t = try self.allocator.create(EiwaType);
                const int_t = try self.allocator.create(EiwaType);
                int_t.* = .Int;
                fn_t.* = .{ .Function = .{
                    .params = &.{},
                    .return_type = int_t,
                    .c_name = try std.fmt.allocPrint(self.allocator, "{s}_hashCode", .{actual_name}),
                } };
                prop_type = fn_t;
            } else if (std.mem.eql(u8, g.name, "equals")) {
                const fn_t = try self.allocator.create(EiwaType);
                const bool_t = try self.allocator.create(EiwaType);
                bool_t.* = .Bool;
                const param_t = try self.allocator.create(EiwaType);
                param_t.* = .{ .Custom = "Stringable" };
                fn_t.* = .{ .Function = .{
                    .params = try self.allocator.dupe(*const EiwaType, &.{param_t}),
                    .return_type = bool_t,
                    .c_name = try std.fmt.allocPrint(self.allocator, "{s}_equals", .{actual_name}),
                } };
                prop_type = fn_t;
            }
        } else if (self.contracts_ast.get(name)) |contract_node| {
            // Member lookup on a contract-typed receiver
            for (contract_node.data.contract_decl.methods) |method| {
                if (method.data == .fun_decl and std.mem.eql(u8, method.data.fun_decl.name, g.name)) {
                    if (method.data.fun_decl.type_ref) |tr| {
                        prop_type = try self.resolveTypeRef(tr);
                    } else {
                        const void_type = try self.allocator.create(EiwaType);
                        void_type.* = .Void;
                        prop_type = void_type;
                    }
                    break;
                }
            }
        } else if (class_node_opt) |class_node| {
            const c = class_node.data.type_decl;
            for (c.primary_constructor) |prop| {
                if (std.mem.eql(u8, prop.name, g.name)) {
                    prop_type = prop.resolved_type orelse self.resolveTypeRef(prop.type_ref) catch null;
                    break;
                }
            }
            if (prop_type == null) {
                for (c.body_fields) |prop| {
                    if (std.mem.eql(u8, prop.name, g.name)) {
                        prop_type = prop.resolved_type orelse self.resolveTypeRef(prop.type_ref) catch null;
                        break;
                    }
                }
            }
            if (prop_type == null) {
                var method_needs_fallback = false;
                for (c.methods) |method| {
                    if (std.mem.eql(u8, method.data.fun_decl.name, g.name)) {
                        if (method.data.fun_decl.type_ref) |tr| {
                            prop_type = try self.resolveTypeRef(tr);
                        } else if (method.data.fun_decl.is_expr_body) {
                            if (method.data.fun_decl.body.resolved_type) |rt| {
                                prop_type = rt;
                            } else {
                                // Expr body whose defining module validates
                                // after this use: do NOT fabricate Void.
                                // Declared contract signatures are consulted
                                // below; Void is only the last resort.
                                method_needs_fallback = true;
                            }
                        } else {
                            const void_type = try self.allocator.create(EiwaType);
                            void_type.* = .Void;
                            prop_type = void_type;
                        }
                        break;
                    }
                }
                if (method_needs_fallback) {
                    for (c.contracts) |contract_name| {
                        const actual_contract = self.alias_map.get(contract_name) orelse contract_name;
                        if (self.contracts_ast.get(actual_contract)) |contract_node| {
                            for (contract_node.data.contract_decl.methods) |method| {
                                if (method.data == .fun_decl and std.mem.eql(u8, method.data.fun_decl.name, g.name)) {
                                    if (method.data.fun_decl.type_ref) |tr| {
                                        prop_type = try self.resolveTypeRef(tr);
                                    } else {
                                        const void_type = try self.allocator.create(EiwaType);
                                        void_type.* = .Void;
                                        prop_type = void_type;
                                    }
                                    break;
                                }
                            }
                        }
                        if (prop_type != null) break;
                    }
                    if (prop_type == null) {
                        const void_type = try self.allocator.create(EiwaType);
                        void_type.* = .Void;
                        prop_type = void_type;
                    }
                }
            }
        } else if (self.unions_ast.get(actual_name)) |union_node| {
            prop_type = try unionMethodType(self, union_node, g.name);
        }
    } else if (base_type.* == .Union) {
        if (core.isClosedUnionShape(self, base_type)) {
            const unode = if (std.mem.eql(u8, g.name, "serialize"))
                try infer_decl_mod.ensureAnonSerialize(self, node, base_type)
            else if (std.mem.eql(u8, g.name, "toString") or std.mem.eql(u8, g.name, "hashCode") or std.mem.eql(u8, g.name, "equals"))
                try infer_decl_mod.ensureAnonStringables(self, node, base_type)
            else
                null;
            if (unode) |u| {
                prop_type = try unionMethodType(self, u, g.name);
            }
        }
    } else if (base_type.* == .Array) {
        if (std.mem.eql(u8, g.name, "length")) {
            const int_t = try self.allocator.create(EiwaType);
            int_t.* = .Int;
            prop_type = int_t;
        } else if (std.mem.eql(u8, g.name, "push")) {
            // Returns a function type that takes T and returns Void
            const fun_t = try self.allocator.create(EiwaType);
            var params = try self.allocator.alloc(*const EiwaType, 1);
            params[0] = base_type.Array;

            const void_t = try self.allocator.create(EiwaType);
            void_t.* = .Void;

            fun_t.* = .{
                .Function = .{
                    .params = params,
                    .return_type = void_t,
                    .c_name = "", // Will be resolved in the C Transpiler
                },
            };
            prop_type = fun_t;
        } else if (std.mem.eql(u8, g.name, "set")) {
            // set(index: Int, val: T): Void
            const fun_t = try self.allocator.create(EiwaType);
            var params = try self.allocator.alloc(*const EiwaType, 2);

            const int_t = try self.allocator.create(EiwaType);
            int_t.* = .Int;

            params[0] = int_t;
            params[1] = base_type.Array;

            const void_t = try self.allocator.create(EiwaType);
            void_t.* = .Void;

            fun_t.* = .{ .Function = .{
                .params = params,
                .return_type = void_t,
                .c_name = "",
            } };
            prop_type = fun_t;
        } else if (std.mem.eql(u8, g.name, "truncate")) {
            // truncate(newSize: Int): Void — sets the raw buffer size slot.
            const fun_t = try self.allocator.create(EiwaType);
            var params = try self.allocator.alloc(*const EiwaType, 1);

            const int_t = try self.allocator.create(EiwaType);
            int_t.* = .Int;
            params[0] = int_t;

            const void_t = try self.allocator.create(EiwaType);
            void_t.* = .Void;

            fun_t.* = .{ .Function = .{
                .params = params,
                .return_type = void_t,
                .c_name = "",
            } };
            prop_type = fun_t;
        }
    }

    if (prop_type == null and std.mem.eql(u8, g.name, "toString")) {
        const fn_type = try self.allocator.create(EiwaType);
        const str_type = try self.allocator.create(EiwaType);
        const actual_str_name = self.alias_map.get("String") orelse "core_String";
        str_type.* = .{ .Custom = actual_str_name };
        fn_type.* = .{ .Function = .{
            .params = &.{},
            .return_type = str_type,
            .receiver = obj_type,
            .c_name = if (base_type.* == .Bool) "core_Bool_toString" else (if (base_type.* == .Int) "core_Int_toString" else "toString"),
        } };
        prop_type = fn_type;
    }

    if (prop_type == null and std.mem.eql(u8, g.name, "hashCode")) {
        const fn_type = try self.allocator.create(EiwaType);
        const int_type = try self.allocator.create(EiwaType);
        int_type.* = .Int;
        fn_type.* = .{ .Function = .{
            .params = &.{},
            .return_type = int_type,
            .receiver = obj_type,
            .c_name = if (base_type.* == .Int) "core_Int_hashCode" else (if (base_type.* == .Bool) "core_Bool_hashCode" else "hashCode"),
        } };
        prop_type = fn_type;
    }

    if (prop_type == null and base_type.* == .Union) {
        const left_t = inferGetExprForSingleType(self, base_type.Union.left, g.name);
        const right_t = inferGetExprForSingleType(self, base_type.Union.right, g.name);
        if (left_t != null and right_t != null) {
            if (self.isCompatible(left_t.?, right_t.?)) {
                prop_type = left_t.?;
            } else {
                const union_res = try self.allocator.create(EiwaType);
                union_res.* = .{ .Union = .{ .left = left_t.?, .right = right_t.? } };
                prop_type = union_res;
            }
        }
    }

    if (prop_type == null) {
        if (self.extension_functions.get(g.name)) |ext_list| {
            for (ext_list.items) |ext_node| {
                const f = ext_node.data.fun_decl;
                if (f.receiver_type) |rt_ref| {
                    const rec_t = self.resolveTypeRef(rt_ref) catch null;
                    if (rec_t) |rt| {
                        if (self.isCompatible(rt, base_type) or self.isCompatible(base_type, rt)) {
                            if (ext_node.resolved_type == null or ext_node.resolved_type.?.* != .Function) {
                                _ = self.inferNode(ext_node, scope) catch null;
                            }
                            prop_type = ext_node.resolved_type;
                            break;
                        }
                    }
                    if (prop_type == null and f.generic_params.len > 0) {
                        if (infer_call_mod.matchGenericExtension(self, self, ext_node, base_type)) |bound| {
                            _ = bound;
                            if (ext_node.resolved_type == null or ext_node.resolved_type.?.* != .Function) {
                                _ = self.inferNode(ext_node, scope) catch null;
                            }
                            prop_type = ext_node.resolved_type;
                            break;
                        }
                    }
                }
            }
        }
    }

    if (prop_type == null and self.registry != null and self.imported_extension_names.contains(g.name)) {
        var mod_it = self.registry.?.modules.iterator();
        while (mod_it.next()) |entry| {
            if (entry.value_ptr.checker.extension_functions.get(g.name)) |ext_list| {
                for (ext_list.items) |ext_node| {
                    const f = ext_node.data.fun_decl;
                    if (f.receiver_type) |rt_ref| {
                        const rec_t = entry.value_ptr.checker.resolveTypeRef(rt_ref) catch null;
                        if (rec_t) |rt| {
                            if (self.isCompatible(rt, base_type) or self.isCompatible(base_type, rt)) {
                                if (ext_node.resolved_type == null or ext_node.resolved_type.?.* != .Function) {
                                    _ = entry.value_ptr.checker.inferNode(ext_node, scope) catch null;
                                }
                                prop_type = ext_node.resolved_type;
                                break;
                            }
                        }
                        if (prop_type == null and f.generic_params.len > 0) {
                            if (infer_call_mod.matchGenericExtension(self, entry.value_ptr.checker, ext_node, base_type)) |bound| {
                                _ = bound;
                                if (ext_node.resolved_type == null or ext_node.resolved_type.?.* != .Function) {
                                    _ = entry.value_ptr.checker.inferNode(ext_node, scope) catch null;
                                }
                                prop_type = ext_node.resolved_type;
                                break;
                            }
                        }
                    }
                }
                if (prop_type != null) break;
            }
        }
    }

    if (prop_type == null) {
        if (lookup_name) |lname| {
            const l_actual = self.alias_map.get(lname) orelse lname;
            var skill_node_opt = self.skills_ast.get(l_actual);
            if (skill_node_opt == null and self.registry != null) {
                var mod_it = self.registry.?.modules.iterator();
                while (mod_it.next()) |entry| {
                    const mod_actual = entry.value_ptr.checker.alias_map.get(l_actual) orelse l_actual;
                    if (entry.value_ptr.checker.skills_ast.get(mod_actual)) |sn| {
                        skill_node_opt = sn;
                        break;
                    }
                }
            }
            if (skill_node_opt) |sn| {
                var method_exists = false;
                for (sn.data.skill_decl.methods) |sm| {
                    if (sm.data == .fun_decl and std.mem.eql(u8, sm.data.fun_decl.name, g.name)) {
                        method_exists = true;
                        break;
                    }
                }
                if (method_exists) {
                    self.reportError(node.line, node.column, "TypeError: Skill '{s}' cannot be used as a value type. Method '{s}' exists in the skill, but skills are not polymorphic.", .{ lname, g.name });
                } else {
                    self.reportError(node.line, node.column, "TypeError: Skill '{s}' cannot be used as a value type — skills are not polymorphic. Use a contract (or concrete type) as parameter.", .{lname});
                }
                return error.TypeError;
            }
            const c_actual = self.alias_map.get(lname) orelse lname;
            if (self.contracts_ast.get(c_actual)) |_| {
                var skill_it = self.skills_ast.iterator();
                while (skill_it.next()) |s_entry| {
                    const sd = s_entry.value_ptr.*.data.skill_decl;
                    var requires = false;
                    for (sd.required_contracts) |req| {
                        const req_actual = self.alias_map.get(req) orelse req;
                        if (std.mem.eql(u8, req_actual, c_actual)) {
                            requires = true;
                            break;
                        }
                    }
                    if (!requires) continue;
                    for (sd.methods) |sm| {
                        if (sm.data == .fun_decl and std.mem.eql(u8, sm.data.fun_decl.name, g.name)) {
                            self.reportError(node.line, node.column, "TypeError: Unresolved property '{s}' on contract '{s}'. Method '{s}' exists in skill '{s}' but is not declared in the contract — declare it in the contract or use a concrete type as parameter.", .{ g.name, lname, g.name, sd.name });
                            return error.TypeError;
                        }
                    }
                }
            }
        }
        // Hint when the member exists as an extension function in another
        // module but was not imported (Phase 83).
        if (self.registry != null and !self.imported_extension_names.contains(g.name)) {
            var hint_it = self.registry.?.modules.iterator();
            while (hint_it.next()) |entry| {
                if (entry.value_ptr.checker.extension_functions.contains(g.name)) {
                    self.reportError(node.line, node.column, "TypeError: Unresolved property '{s}' on type {f}. Extension function '{s}' exists in module '{s}' — add it to your imports.", .{ g.name, obj_type.*, g.name, entry.key_ptr.* });
                    return error.TypeError;
                }
            }
        }
    }

    // Companion `T.deserialize` for structural receivers (no lookup name).
    // Stays top-level: nesting it in the lookup block would hide it.
    if (prop_type == null and std.mem.eql(u8, g.name, "deserialize") and g.object.data == .identifier) {
        if (core.isClosedUnionShape(self, obj_type)) {
            const unode = try infer_decl_mod.ensureAnonDeserialize(self, node, obj_type);
            const actual_c = unode.data.union_decl.resolved_c_name.?;
            if (self.objects_ast.get(actual_c)) |obj_node| {
                for (obj_node.data.object_decl.members) |member| {
                    if (member.data == .fun_decl and std.mem.eql(u8, member.data.fun_decl.name, g.name)) {
                        // Heal hollow bodies generated during the declaration
                        // pass (fun bodies infer in a later pass).
                        if (member.resolved_type == null or (self.pass != .declaration and member.data.fun_decl.body.resolved_type == null)) {
                            _ = try self.inferNode(member, scope);
                        }
                        prop_type = member.resolved_type;
                        break;
                    }
                }
            }
        }
    }

    if (prop_type == null) {
        self.reportError(node.line, node.column, "TypeError: Unresolved property '{s}' on type {f}.", .{ g.name, obj_type.* });
        return error.TypeError;
    }

    if (isNullable(obj_type) and g.is_safe) {
        t.* = .{ .Union = .{
            .left = prop_type.?,
            .right = try self.allocator.create(EiwaType),
        } };
        @constCast(t.Union.right).* = .Null;
    } else {
        // Warn on `?.` over a narrowed binding (no-op).
        if (g.is_safe and g.object.data == .identifier) {
            const recv_name = g.object.data.identifier.name;
            if (scope.lookupVariableSymbol(recv_name)) |vs| {
                if (vs.is_narrowed) {
                    self.reportWarning(node.line, node.column, "Redundant safe call (?.) on non-nullable receiver '{s}' — the null check already narrowed it.", .{recv_name});
                }
            }
        }
        t.* = prop_type.?.*;
    }
}

pub fn inferSetExpr(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    var s = &node.data.set_expr;
    const obj_type = try self.inferNode(s.object, scope);
    const assigned_type = try self.inferNode(s.value, scope);

    if (s.object.data == .identifier) {
        const class_name = s.object.data.identifier.name;
        const actual_class_name = self.alias_map.get(class_name) orelse class_name;
        if (self.objects_ast.contains(actual_class_name)) {
            s.object.data.identifier.resolved_c_name = actual_class_name;
            const obj_node = self.objects_ast.get(actual_class_name).?;
            const obj = obj_node.data.object_decl;
            var found_prop = false;
            for (obj.members) |member| {
                if (member.data == .var_decl and std.mem.eql(u8, member.data.var_decl.name, s.name)) {
                    found_prop = true;
                    if (member.resolved_type == null) {
                        _ = try self.inferNode(member, scope);
                    }
                    const v = member.data.var_decl;
                    if (!v.is_mut) {
                        self.reportError(node.line, node.column, "TypeError: Cannot assign to constant property '{s}' of object '{s}'.", .{ s.name, class_name });
                        return error.TypeError;
                    }
                    const prop_type = member.resolved_type.?;
                    if (!self.isCompatible(prop_type, assigned_type)) {
                        self.reportError(node.line, node.column, "TypeError: Expected {f} but found {f} when setting static property '{s}'.", .{ prop_type.*, assigned_type.*, s.name });
                        return error.TypeError;
                    }
                    break;
                }
            }
            if (!found_prop) {
                self.reportError(node.line, node.column, "TypeError: Unresolved static property '{s}' on object '{s}'.", .{ s.name, class_name });
                return error.TypeError;
            }
            t.* = assigned_type.*;
            return;
        }
    }

    const base_type = extractBaseType(obj_type);
    var lookup_name: ?[]const u8 = null;
    switch (base_type.*) {
        .Custom => |n| lookup_name = self.alias_map.get(n) orelse n,
        .GenericInstance => |gi| {
            const actual_gi_base = self.alias_map.get(gi.base_name) orelse gi.base_name;
            var mangled = ArrayList(u8).init(self.allocator);
            try mangled.appendSlice(actual_gi_base);
            try mangled.appendSlice("_");
            for (gi.type_args, 0..) |t_arg, i| {
                if (i > 0) try mangled.appendSlice("_");
                try t_arg.formatSafe(mangled.writer());
            }
            const m_name = try mangled.toOwnedSlice();
            lookup_name = self.alias_map.get(m_name) orelse m_name;
        },
        else => {},
    }

    if (lookup_name) |name| {
        var actual_name = name;
        if (!self.classes_ast.contains(actual_name) and std.mem.indexOf(u8, actual_name, " | ") != null) {
            var buf = ArrayList(u8).init(self.allocator);
            var it = std.mem.splitSequence(u8, actual_name, " | ");
            var idx: usize = 0;
            while (it.next()) |part| : (idx += 1) {
                if (idx > 0) try buf.appendSlice("_or_");
                try buf.appendSlice(part);
            }
            actual_name = try buf.toOwnedSlice();
        }
        var class_node_opt = self.classes_ast.get(actual_name);
        if (class_node_opt == null and self.registry != null) {
            var mod_it = self.registry.?.modules.iterator();
            while (mod_it.next()) |entry| {
                const mod_actual = entry.value_ptr.checker.alias_map.get(actual_name) orelse actual_name;
                if (entry.value_ptr.checker.classes_ast.get(mod_actual)) |bn| {
                    class_node_opt = bn;
                    break;
                }
            }
        }
        if (class_node_opt == null and base_type.* == .GenericInstance) {
            const gi_base = self.alias_map.get(base_type.GenericInstance.base_name) orelse base_type.GenericInstance.base_name;
            class_node_opt = self.classes_ast.get(gi_base);
            if (class_node_opt == null and self.registry != null) {
                var mod_it = self.registry.?.modules.iterator();
                while (mod_it.next()) |entry| {
                    const mod_actual = entry.value_ptr.checker.alias_map.get(gi_base) orelse gi_base;
                    if (entry.value_ptr.checker.classes_ast.get(mod_actual)) |bn| {
                        class_node_opt = bn;
                        break;
                    }
                }
            }
        }
        var found_prop = false;
        if (class_node_opt) |class_node| {
            const c = class_node.data.type_decl;
            for (c.primary_constructor) |prop| {
                if (std.mem.eql(u8, prop.name, s.name)) {
                    found_prop = true;
                    if (!prop.is_mut) {
                        self.reportError(node.line, node.column, "TypeError: Cannot assign to constant property '{s}' of type {f}.", .{ s.name, base_type.* });
                        return error.TypeError;
                    }
                    const prop_type = prop.resolved_type orelse (self.resolveTypeRef(prop.type_ref) catch null);
                    if (prop_type) |pt| {
                        if (!self.isCompatible(pt, assigned_type)) {
                            self.reportError(node.line, node.column, "TypeError: Expected {f} but found {f} when setting property '{s}'.", .{ pt.*, assigned_type.*, s.name });
                            return error.TypeError;
                        }
                        if (infer_expr_mod.unionTargetOf(self, pt)) |u_src| {
                            const a_base = extractBaseType(assigned_type);
                            if (a_base.* == .Custom) {
                                const a_actual = self.alias_map.get(a_base.Custom) orelse a_base.Custom;
                                const u_actual = self.alias_map.get(u_src) orelse u_src;
                                if (!std.mem.eql(u8, a_actual, u_actual)) {
                                    s.value = try infer_expr_mod.wrapUnionUpcast(self, node, s.value, u_src);
                                    _ = try self.inferNode(s.value, scope);
                                }
                            }
                        } else if (try infer_expr_mod.structuralUpcastWrap(self, node, s.value, pt, assigned_type)) |wrapped| {
                            s.value = wrapped;
                            _ = try self.inferNode(s.value, scope);
                        }
                        // sentinel-box scalars bound to nullable fields.
                        if (type_system.isNullableScalar(pt) and type_system.isRawScalar(assigned_type)) {
                            s.value.box_nullable_scalar = true;
                        }
                    }
                    break;
                }
            }
            if (!found_prop) {
                for (c.body_fields) |prop| {
                    if (std.mem.eql(u8, prop.name, s.name)) {
                        found_prop = true;
                        if (!prop.is_mut) {
                            self.reportError(node.line, node.column, "TypeError: Cannot assign to constant property '{s}' of type {f}.", .{ s.name, base_type.* });
                            return error.TypeError;
                        }
                        const prop_type = prop.resolved_type orelse (self.resolveTypeRef(prop.type_ref) catch null);
                        if (prop_type) |pt| {
                            if (!self.isCompatible(pt, assigned_type)) {
                                self.reportError(node.line, node.column, "TypeError: Expected {f} but found {f} when setting property '{s}'.", .{ pt.*, assigned_type.*, s.name });
                                return error.TypeError;
                            }
                            if (infer_expr_mod.unionTargetOf(self, pt)) |u_src| {
                                const a_base = extractBaseType(assigned_type);
                                if (a_base.* == .Custom) {
                                    const a_actual = self.alias_map.get(a_base.Custom) orelse a_base.Custom;
                                    const u_actual = self.alias_map.get(u_src) orelse u_src;
                                    if (!std.mem.eql(u8, a_actual, u_actual)) {
                                        s.value = try infer_expr_mod.wrapUnionUpcast(self, node, s.value, u_src);
                                        _ = try self.inferNode(s.value, scope);
                                    }
                                }
                            } else if (try infer_expr_mod.structuralUpcastWrap(self, node, s.value, pt, assigned_type)) |wrapped| {
                                s.value = wrapped;
                                _ = try self.inferNode(s.value, scope);
                            }
                            // sentinel-box scalars bound to nullable fields.
                            if (type_system.isNullableScalar(pt) and type_system.isRawScalar(assigned_type)) {
                                s.value.box_nullable_scalar = true;
                            }
                        }
                        break;
                    }
                }
            }
        }
        if (!found_prop) {
            self.reportError(node.line, node.column, "TypeError: Unresolved property '{s}' on type {f}.", .{ s.name, base_type.* });
            return error.TypeError;
        }
    }

    t.* = assigned_type.*;
}

fn isNativeArrayType(t: *const EiwaType) bool {
    switch (t.*) {
        .Array => return true,
        .Custom => |n| return std.mem.startsWith(u8, n, "NativeArray") or std.mem.startsWith(u8, n, "EiwaArray"),
        .GenericInstance => |gi| return std.mem.startsWith(u8, gi.base_name, "NativeArray") or std.mem.startsWith(u8, gi.base_name, "Array"),
        else => return false,
    }
}

fn extractArrayElemType(self: *TypeChecker, obj_type: *const EiwaType) !*const EiwaType {
    switch (obj_type.*) {
        .Array => |elem| return elem,
        .GenericInstance => |gi| {
            if (gi.type_args.len > 0) return gi.type_args[0];
        },
        .Custom => |name| {
            if (std.mem.startsWith(u8, name, "NativeArray<") and std.mem.endsWith(u8, name, ">")) {
                const elem_str = name[12 .. name.len - 1];
                const dummy_ref = try self.allocator.create(ast.ASTTypeRef);
                dummy_ref.* = .{ .name = elem_str, .generic_args = &.{}, .is_array = false, .is_nullable = false };
                return try self.resolveTypeRef(dummy_ref);
            }
        },
        else => {},
    }
    const void_t = try self.allocator.create(EiwaType);
    void_t.* = .Void;
    return void_t;
}

pub fn inferIndexExpr(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    const i = node.data.index_expr;
    const obj_type = try self.inferNode(i.object, scope);

    if (!isNativeArrayType(obj_type) and (obj_type.* == .Custom or obj_type.* == .GenericInstance)) {
        const base_type = extractBaseType(obj_type);
        var name_opt: ?[]const u8 = null;
        switch (base_type.*) {
            .Custom => |n| name_opt = n,
            .GenericInstance => |gi| name_opt = gi.base_name,
            else => {},
        }
        if (name_opt) |name| {
            const lookup = self.alias_map.get(name) orelse name;
            if (self.classes_ast.get(lookup)) |cn| {
                for (cn.data.type_decl.methods) |m| {
                    if (m.data == .fun_decl and std.mem.eql(u8, m.data.fun_decl.name, "get")) {
                        var has_op = false;
                        for (m.data.fun_decl.modifiers) |mod| {
                            if (mod == .kw_operator) {
                                has_op = true;
                                break;
                            }
                        }
                        if (!has_op) {
                            self.reportError(node.line, node.column, "TypeError: Method 'get' on type '{s}' must be marked with 'operator' modifier to support index operator '[]'.", .{cn.data.type_decl.name});
                            return error.TypeError;
                        }
                    }
                }
            }
        }

        // Redireciona para object.get(index)
        const get_ident = try self.allocator.create(ASTNode);
        get_ident.* = .{ .line = node.line, .column = node.column, .resolved_type = null, .data = .{ .identifier = .{ .name = "get", .resolved_c_name = null } } };

        const get_expr = try self.allocator.create(ASTNode);
        get_expr.* = .{ .line = node.line, .column = node.column, .resolved_type = null, .data = .{ .get_expr = .{ .object = i.object, .name = "get", .is_safe = false } } };

        var args = try self.allocator.alloc(*ASTNode, 1);
        args[0] = i.index;

        node.data = .{ .call_expr = .{ .callee = get_expr, .arguments = args } };

        try infer_call_mod.inferCallExpr(self, node, scope, t);
        return;
    }

    if (!isNativeArrayType(obj_type)) {
        self.reportError(node.line, node.column, "TypeError: Index operator '[]' can only be used on arrays or objects with .get(). Found {f}.", .{obj_type.*});
        return error.TypeError;
    }

    const index_type = try self.inferNode(i.index, scope);
    if (index_type.* != .Int) {
        self.reportError(node.line, node.column, "TypeError: Array index must be Int. Found {f}.", .{index_type.*});
        return error.TypeError;
    }

    t.* = (try extractArrayElemType(self, obj_type)).*;
}

pub fn inferIndexSetExpr(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    const i = node.data.index_set_expr;
    const obj_type = try self.inferNode(i.object, scope);

    if (!isNativeArrayType(obj_type) and (obj_type.* == .Custom or obj_type.* == .GenericInstance)) {
        // Redireciona para object.put(index, value) ou object.set(index, value)
        const get_ident = try self.allocator.create(ASTNode);
        get_ident.* = .{ .line = node.line, .column = node.column, .resolved_type = null, .data = .{ .identifier = .{ .name = "put", .resolved_c_name = null } } };

        const get_expr = try self.allocator.create(ASTNode);
        get_expr.* = .{ .line = node.line, .column = node.column, .resolved_type = null, .data = .{ .get_expr = .{ .object = i.object, .name = "put", .is_safe = false } } };

        var args = try self.allocator.alloc(*ASTNode, 2);
        args[0] = i.index;
        args[1] = i.value;

        node.data = .{ .call_expr = .{ .callee = get_expr, .arguments = args } };

        try infer_call_mod.inferCallExpr(self, node, scope, t);
        return;
    }

    if (!isNativeArrayType(obj_type)) {
        self.reportError(node.line, node.column, "TypeError: Index assignment operator '[]=' can only be used on arrays or objects with .put(). Found {f}.", .{obj_type.*});
        return error.TypeError;
    }

    const elem_type = try extractArrayElemType(self, obj_type);
    const index_type = try self.inferNode(i.index, scope);
    if (index_type.* != .Int) {
        self.reportError(node.line, node.column, "TypeError: Array index must be Int. Found {f}.", .{index_type.*});
        return error.TypeError;
    }

    const value_type = try self.inferNode(i.value, scope);
    if (!self.isCompatible(elem_type, value_type)) {
        self.reportError(node.line, node.column, "TypeError: Cannot assign {f} to array of {f}.", .{ value_type.*, elem_type.* });
        return error.TypeError;
    }

    t.* = .Void;
}
