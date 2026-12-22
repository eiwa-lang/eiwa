const std = @import("std");
const compat = @import("../compat.zig");
const ArrayList = compat.ArrayList;
const ast = @import("../ast.zig");
const core = @import("core.zig");

const ASTNode = core.ASTNode;
const TypeChecker = core.TypeChecker;
const Scope = core.Scope;
const EiwaType = core.EiwaType;
const extractBaseType = core.extractBaseType;
const isNullable = core.isNullable;

pub const inferCallExpr = @import("infer_call.zig").inferCallExpr;
pub const inferGetExpr = @import("infer_member.zig").inferGetExpr;
pub const inferSetExpr = @import("infer_member.zig").inferSetExpr;
pub const inferIndexExpr = @import("infer_member.zig").inferIndexExpr;
pub const inferIndexSetExpr = @import("infer_member.zig").inferIndexSetExpr;
pub const inferArrayLiteral = @import("infer_literal.zig").inferArrayLiteral;
pub const inferMapLiteral = @import("infer_literal.zig").inferMapLiteral;
const checkLambdaBreaks = @import("infer_stmt.zig").checkLambdaBreaks;
const markTrailingValue = @import("infer_stmt.zig").markTrailingValue;


fn isValidType(self: *TypeChecker, t: *const EiwaType) bool {
    switch (t.*) {
        .Int, .Bool, .String, .Void, .Null => return true,
        .Pointer => |elem| return isValidType(self, elem),
        .Array => |elem| return isValidType(self, elem),
        .Custom => |name| {
            var actual_name = name;
            if (std.mem.endsWith(u8, actual_name, "Opt")) {
                actual_name = actual_name[0 .. actual_name.len - 3];
            }
            return self.classes_ast.contains(actual_name) or self.global_scope.lookupVariable(actual_name) != null;
        },
        .Union => |u| return isValidType(self, u.left) and isValidType(self, u.right),
        else => return false,
    }
}

/// Source union name behind a (possibly nullable) expected type, if any.
pub fn unionTargetOf(self: *TypeChecker, typ: *const EiwaType) ?[]const u8 {
    const b = extractBaseType(typ);
    if (b.* != .Custom) return null;
    const actual = self.alias_map.get(b.Custom) orelse b.Custom;
    if (self.unions_ast.get(actual)) |u| return u.data.union_decl.name;
    return null;
}

/// Structural upcast (`member as (A | B)`): the target TR is rebuilt from
/// members so checking and emission reuse the unmodified `as` machinery.
/// Null unless closed with an entry, or the value needs no fattening.
pub fn structuralUpcastWrap(self: *TypeChecker, node: *ASTNode, value: *ASTNode, expected: *const EiwaType, assigned: *const EiwaType) anyerror!?*ASTNode {
    if (unionTargetOf(self, expected) != null) return null;
    const stripped = core.stripNull(expected);
    if (stripped.* != .Union) return null;
    const members = core.closedUnionOf(self, stripped) orelse return null;
    if (members.len == 0) return null;
    const abase = extractBaseType(assigned);
    switch (abase.*) {
        .Custom, .String, .Int, .Double, .Bool => {},
        else => return null,
    }
    var targs = try self.allocator.alloc(*const ast.ASTTypeRef, members.len);
    for (members, 0..) |mm, i| {
        const tr = try self.allocator.create(ast.ASTTypeRef);
        tr.* = .{
            .name = mm.canonical,
            .generic_args = &.{},
            .is_array = false,
            .is_nullable = false,
        };
        targs[i] = tr;
    }
    const utr = try self.allocator.create(ast.ASTTypeRef);
    utr.* = .{
        .name = "",
        .generic_args = &.{},
        .is_array = false,
        .is_nullable = false,
        .union_types = targs,
    };
    const as_node = try self.allocator.create(ASTNode);
    as_node.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .as_expr = .{ .value = value, .type_ref = utr } },
    };
    return as_node;
}

/// Explicit upcast carrying member values into union slots.
pub fn wrapUnionUpcast(self: *TypeChecker, node: *ASTNode, value: *ASTNode, union_src: []const u8) anyerror!*ASTNode {
    const tr = try self.allocator.create(ast.ASTTypeRef);
    tr.* = .{
        .name = union_src,
        .generic_args = &.{},
        .is_array = false,
        .is_nullable = false,
    };
    const as_node = try self.allocator.create(ASTNode);
    as_node.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .as_expr = .{ .value = value, .type_ref = tr } },
    };
    return as_node;
}

fn recordBoxSite(decl_node: ?*ast.ASTNode, node: *ASTNode, allocator: std.mem.Allocator) !void {
    const decl = decl_node orelse return;
    switch (decl.data) {
        .var_decl => |*vd| {
            if (vd.boxed_sites == null) {
                const list = try allocator.create(compat.ArrayList(*ast.ASTNode));
                list.* = compat.ArrayList(*ast.ASTNode).init(allocator);
                vd.boxed_sites = list;
            }
            try vd.boxed_sites.?.append(node);
        },
        else => {},
    }
}

fn retroBoxSites(decl: *ast.ASTNode) void {
    switch (decl.data) {
        .var_decl => |*vd| {
            const list = vd.boxed_sites orelse return;
            for (list.items) |site| {
                switch (site.data) {
                    .assignment => |*asg| asg.is_boxed = true,
                    .identifier => |*id| {
                        if (!id.is_box_ref) id.is_boxed = true;
                    },
                    else => {},
                }
            }
        },
        else => {},
    }
}

pub fn inferAssignment(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    const a = &node.data.assignment;
    var assigned_type: *const EiwaType = undefined;
    if (scope.lookupVariableSymbol(a.name)) |vs| {
        if (vs.is_mut) {
            if (outerMemberOwner(self, a.name, scope)) |ot| {
                const target_name = a.name;
                const target_value = a.value;
                const obj = try self.allocator.create(ASTNode);
                obj.* = .{
                    .line = node.line,
                    .column = node.column,
                    .resolved_type = ot,
                    .data = .{ .identifier = .{
                        .name = "this",
                        .resolved_c_name = null,
                        .is_outer_this = true,
                    } },
                };
                node.data = .{ .set_expr = .{
                    .object = obj,
                    .name = target_name,
                    .value = target_value,
                    .is_safe = false,
                } };
                node.resolved_type = null;
                try inferSetExpr(self, node, scope, t);
                return;
            }
        }
        a.value.expected_type = vs.eiwa_type;
        a.value.resolved_type = null;
        markTrailingValue(a.value, true);
        assigned_type = try self.inferNode(a.value, scope);
        if (!vs.is_mut) {
            self.reportError(node.line, node.column, "TypeError: Cannot reassign constant variable '{s}'.", .{a.name});
            return error.TypeError;
        }
        const expected = vs.eiwa_type;
        if (!self.isCompatible(expected, assigned_type)) {
            self.reportError(node.line, node.column, "TypeError: Expected {f} but found {f} when reassigning variable '{s}'.", .{ expected.*, assigned_type.*, a.name });
            return error.TypeError;
        }
        if (unionTargetOf(self, expected)) |u_src| {
            const a_base = extractBaseType(assigned_type);
            if (a_base.* == .Custom) {
                const a_actual = self.alias_map.get(a_base.Custom) orelse a_base.Custom;
                const u_actual = self.alias_map.get(u_src) orelse u_src;
                if (!std.mem.eql(u8, a_actual, u_actual)) {
                    a.value = try wrapUnionUpcast(self, node, a.value, u_src);
                    assigned_type = try self.inferNode(a.value, scope);
                }
            }
        } else if (try structuralUpcastWrap(self, node, a.value, expected, assigned_type)) |wrapped| {
            a.value = wrapped;
            assigned_type = try self.inferNode(a.value, scope);
        }
        a.is_boxed = vs.is_boxed;
        if (vs.is_mut) {
            try recordBoxSite(vs.decl_node, node, self.allocator);
        }

        var cap_scope: ?*Scope = scope;
        var cap_crossed = false;
        var cap_target: ?*Scope = null;
        while (cap_scope) |s| {
            if (s.symbols.contains(a.name)) {
                cap_target = s;
                break;
            }
            // Stop at an enclosing `this` owner (a class body) — property
            // targets are handled below. Receiver-lambda scopes also define
            // `this` but are part of the lambda, so they must be crossed to
            // reach captured variables declared in the enclosing function.
            if (s.symbols.contains("this") and !s.is_receiver_boundary) break;
            if (s.is_function_boundary) cap_crossed = true;
            cap_scope = s.parent;
        }
        if (cap_crossed) {
            if (cap_target) |ts_scope| {
                const is_prop_target = if (self.current_class_props) |props|
                    props.contains(a.name)
                else
                    false;
                if (!is_prop_target) {
                    if (ts_scope.symbols.getPtr(a.name)) |sym_ptr| {
                        var sym = sym_ptr.*;
                        if (sym.variable) |v| {
                            if (v.is_mut) {
                                var new_v = v;
                                new_v.is_boxed = true;
                                sym.variable = new_v;
                                a.is_boxed = true;
                                if (v.decl_node) |decl| {
                                    decl.data.var_decl.is_boxed = true;
                                    retroBoxSites(decl);
                                }
                                sym_ptr.* = sym;
                            }
                        }
                    }
                }
            }
        }

        if (self.current_class_props) |props| {
            if (props.contains(a.name)) {
                var curr: ?*Scope = scope;
                while (curr) |s| {
                    if (s.symbols.contains("this")) {
                        a.is_class_property = true;
                        a.owner_type_c_name = self.current_type_c_name;
                        break;
                    }
                    if (s.symbols.contains(a.name)) {
                        break;
                    }
                    curr = s.parent;
                }
            }
        }
    } else {
        self.reportError(node.line, node.column, "TypeError: Undeclared variable '{s}'.", .{a.name});
        return error.TypeError;
    }
    t.* = assigned_type.*;
}

pub fn inferUnaryExpr(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    const u = node.data.unary_expr;
    const op_type = try self.inferNode(u.operand, scope);
    
    if (u.operator == .bang_bang) {
        // Warn on `!!` over a narrowed binding (no-op).
        if (u.operand.data == .identifier) {
            const op_name = u.operand.data.identifier.name;
            if (scope.lookupVariableSymbol(op_name)) |vs| {
                if (vs.is_narrowed) {
                    self.reportWarning(node.line, node.column, "Redundant non-null assertion (!!) on non-nullable '{s}' — the null check already narrowed it.", .{op_name});
                }
            }
        }
        t.* = extractBaseType(op_type).*;
    } else if (u.operator == .bang) {
        if (op_type.* != .Bool) {
            self.reportError(node.line, node.column, "TypeError: Operator '!' requires a Bool operand, but got {f}.", .{op_type.*});
            return error.TypeError;
        }
        t.* = .Bool;
    } else if (u.operator == .minus) {
        if (op_type.* != .Int and op_type.* != .Double) {
            self.reportError(node.line, node.column, "TypeError: Operator '-' requires an Int or Double operand, but got {f}.", .{op_type.*});
            return error.TypeError;
        }
        t.* = op_type.*;
    } else if (u.operator == .tilde) {
        if (op_type.* != .Int) {
            self.reportError(node.line, node.column, "TypeError: Operator '~' requires an Int operand, but got {f}.", .{op_type.*});
            return error.TypeError;
        }
        t.* = .Int;
    } else {
        self.reportError(node.line, node.column, "TypeError: Unknown unary operator.", .{});
        return error.TypeError;
    }
}

pub fn inferBinaryExpr(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    const b = node.data.binary_expr;
    if (b.op == .and_and or b.op == .or_or) {
        return try inferLogicExpr(self, node, scope, t);
    }
    // The elvis LHS counts as a value (a trailing `if`/`when`/`try` yields
    // instead of staying `Void`). Only turns prior errors into values.
    if (b.op == .elvis) markTrailingValue(b.left, true);
    const left_type = try self.inferNode(b.left, scope);
    if ((b.op == .eq_eq or b.op == .bang_eq) and b.right.data == .identifier and b.right.expected_type == null and self.typeHasEnum(left_type)) {
        b.right.expected_type = left_type;
    }
    const right_type = try self.inferNode(b.right, scope);

    if (b.op == .elvis) {
        const l_base = extractBaseType(left_type);
        if (!self.isCompatible(l_base, right_type)) {
            self.reportError(node.line, node.column, "TypeError: Elvis right-hand side {f} is incompatible with left base type {f}.", .{ right_type.*, l_base.* });
            return error.TypeError;
        }
        t.* = l_base.*;
        return;
    }

    switch (b.op) {
        .plus => {
            if (left_type.* == .Int and right_type.* == .Int) {
                t.* = .Int;
            } else if ((left_type.* == .Int or left_type.* == .Double) and (right_type.* == .Int or right_type.* == .Double)) {
                t.* = .Double;
            } else if (std.meta.activeTag(left_type.*) == .Pointer and right_type.* == .Int) {
                t.* = left_type.*;
            } else {
                const get_expr_node = try self.allocator.create(ASTNode);
                get_expr_node.* = .{
                    .line = node.line,
                    .column = node.column,
                    .resolved_type = null,
                    .data = .{ .get_expr = .{ .object = b.left, .name = "plus", .is_safe = false } },
                };

                var args = try self.allocator.alloc(*ASTNode, 1);
                args[0] = b.right;

                node.data = .{ .call_expr = .{ .callee = get_expr_node, .arguments = args } };
                try inferCallExpr(self, node, scope, t);
            }
        },
        .minus => {
            if (left_type.* == .Int and right_type.* == .Int) {
                t.* = .Int;
            } else if ((left_type.* == .Int or left_type.* == .Double) and (right_type.* == .Int or right_type.* == .Double)) {
                t.* = .Double;
            } else if (std.meta.activeTag(left_type.*) == .Pointer and std.meta.activeTag(right_type.*) == .Pointer) {
                t.* = .Int;
            } else {
                const get_expr_node = try self.allocator.create(ASTNode);
                get_expr_node.* = .{ .line = node.line, .column = node.column, .resolved_type = null, .data = .{ .get_expr = .{ .object = b.left, .name = "minus", .is_safe = false } } };

                var args = try self.allocator.alloc(*ASTNode, 1);
                args[0] = b.right;

                node.data = .{ .call_expr = .{ .callee = get_expr_node, .arguments = args } };
                try inferCallExpr(self, node, scope, t);
            }
        },
        .star => {
            if ((left_type.* == .Int or left_type.* == .Double) and (right_type.* == .Int or right_type.* == .Double)) {
                if (left_type.* == .Double or right_type.* == .Double) {
                    t.* = .Double;
                } else {
                    t.* = .Int;
                }
            } else {
                const get_expr_node = try self.allocator.create(ASTNode);
                get_expr_node.* = .{ .line = node.line, .column = node.column, .resolved_type = null, .data = .{ .get_expr = .{ .object = b.left, .name = "times", .is_safe = false } } };

                var args = try self.allocator.alloc(*ASTNode, 1);
                args[0] = b.right;

                node.data = .{ .call_expr = .{ .callee = get_expr_node, .arguments = args } };
                try inferCallExpr(self, node, scope, t);
            }
        },
        .slash => {
            if ((left_type.* == .Int or left_type.* == .Double) and (right_type.* == .Int or right_type.* == .Double)) {
                if (left_type.* == .Double or right_type.* == .Double) {
                    t.* = .Double;
                } else {
                    t.* = .Int;
                }
            } else {
                const get_expr_node = try self.allocator.create(ASTNode);
                get_expr_node.* = .{ .line = node.line, .column = node.column, .resolved_type = null, .data = .{ .get_expr = .{ .object = b.left, .name = "div", .is_safe = false } } };

                var args = try self.allocator.alloc(*ASTNode, 1);
                args[0] = b.right;

                node.data = .{ .call_expr = .{ .callee = get_expr_node, .arguments = args } };
                try inferCallExpr(self, node, scope, t);
            }
        },
        .percent => {
            if ((left_type.* == .Int or left_type.* == .Double) and (right_type.* == .Int or right_type.* == .Double)) {
                if (left_type.* == .Double or right_type.* == .Double) {
                    t.* = .Double;
                } else {
                    t.* = .Int;
                }
            } else {
                const get_expr_node = try self.allocator.create(ASTNode);
                get_expr_node.* = .{ .line = node.line, .column = node.column, .resolved_type = null, .data = .{ .get_expr = .{ .object = b.left, .name = "rem", .is_safe = false } } };

                var args = try self.allocator.alloc(*ASTNode, 1);
                args[0] = b.right;

                node.data = .{ .call_expr = .{ .callee = get_expr_node, .arguments = args } };
                try inferCallExpr(self, node, scope, t);
            }
        },
        .eq_eq, .bang_eq, .less, .greater, .less_eq, .greater_eq => {
            if ((b.op == .eq_eq or b.op == .bang_eq) and (left_type.* == .Null) != (right_type.* == .Null)) {
                const other_type = if (left_type.* == .Null) right_type else left_type;
                if (!isNullable(other_type)) {
                    if (b.op == .eq_eq) {
                        self.reportError(node.line, node.column, "TypeError: Cannot compare non-nullable type {f} with null; use {f}? or {f} | Null.", .{ other_type.*, other_type.*, other_type.* });
                        return error.TypeError;
                    }
                    if (node.line != 0) {
                        self.reportWarning(node.line, node.column, "Redundant '!= null' check: type {f} is not nullable.", .{other_type.*});
                    }
                }
            }
            t.* = .Bool;
        },
        .amp, .pipe, .caret, .shift_left, .shift_right => {
            if (left_type.* != .Int or right_type.* != .Int) {
                self.reportError(node.line, node.column, "TypeError: Bitwise operators require Int operands, but got {f} and {f}.", .{ left_type.*, right_type.* });
                return error.TypeError;
            }
            t.* = .Int;
        },
        .kw_of => {
            const node_ident = try self.allocator.create(ASTNode);
            node_ident.* = .{ .line = node.line, .column = node.column, .expected_type = node.expected_type, .resolved_type = null, .data = .{ .identifier = .{ .name = "Node", .resolved_c_name = null } } };
            
            const null_lit = try self.allocator.create(ASTNode);
            null_lit.* = .{ .line = node.line, .column = node.column, .resolved_type = null, .data = .null_literal };
            
            var args = try self.allocator.alloc(*ASTNode, 3);
            args[0] = b.left;
            args[1] = b.right;
            args[2] = null_lit;
            
            node.data = .{ .call_expr = .{ .callee = node_ident, .arguments = args } };
            try inferCallExpr(self, node, scope, t);
        },
        else => return error.TypeError,
    }
}

fn inferLogicExpr(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    const b = node.data.binary_expr;
    const left_type = try self.inferNode(b.left, scope);
    _ = left_type;
    var names = ArrayList([]const u8).init(self.allocator);
    defer names.deinit();
    if (b.op == .and_and) {
        try core.collectThenNarrowings(b.left, &names);
    } else {
        try core.collectElseNarrowings(b.left, &names);
    }
    var local: Scope = undefined;
    var has_local = false;
    if (names.items.len > 0) {
        local = Scope.init(self.allocator, scope);
        if (try self.applyNarrowings(scope, &local, names.items)) {
            has_local = true;
        } else {
            local.deinit();
        }
    }
    const right_type = try self.inferNode(b.right, if (has_local) &local else scope);
    _ = right_type;
    if (has_local) local.deinit();
    t.* = .Bool;
}

fn outerMemberOwner(self: *TypeChecker, name: []const u8, scope: *Scope) ?*const EiwaType {
    var cur: ?*Scope = scope;
    var defining: ?*Scope = null;
    while (cur) |s| {
        if (s.symbols.getPtr(name)) |sym_ptr| {
            if (sym_ptr.*.variable != null) {
                defining = s;
                break;
            }
        }
        cur = s.parent;
    }
    const D = defining orelse return null;
    if (D.is_function_boundary or D.is_lambda_boundary) return null;
    var owner_this: ?*const EiwaType = null;
    if (D.symbols.getPtr("this")) |sym_ptr| {
        if (sym_ptr.*.variable) |v| owner_this = v.eiwa_type;
    }
    const ot = owner_this orelse return null;
    const outer = TypeChecker.outermostThisType(scope) orelse return null;
    const inner = scope.lookupVariable("this") orelse return null;
    if (!self.sameReceiverType(ot, outer)) return null;
    if (self.sameReceiverType(inner, ot)) return null;
    return ot;
}

pub fn inferIdentifier(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    var i = &node.data.identifier;
    if (scope.lookupVariableSymbol(i.name)) |vs| {
        // Locals shadow same-named functions/imports: only root-scope
        // entities keep their aliased C name (imported `prefix_name` globals).
        var is_local = false;
        var owner: ?*Scope = scope;
        while (owner) |s| {
            if (s.symbols.contains(i.name)) {
                if (s.parent != null) is_local = true;
                break;
            }
            owner = s.parent;
        }
        // A declared variable shadows any same-named function, even at root
        // scope (the alias names the shadowed function).
        const shadows_fn = if (vs.decl_node) |decl| decl.data == .var_decl and decl.data.var_decl.resolved_c_name == null else false;
        if (is_local or shadows_fn) {
            i.resolved_c_name = null;
        } else if (self.alias_map.get(i.name)) |c_name| {
            i.resolved_c_name = c_name;
        }
        i.is_boxed = vs.is_boxed;
        if (vs.is_mut) {
            try recordBoxSite(vs.decl_node, node, self.allocator);
        }
        if (self.current_class_props) |props| {
            if (props.contains(i.name)) {
                var curr: ?*Scope = scope;
                while (curr) |s| {
                    if (s.symbols.contains("this")) {
                        i.is_class_property = true;
                        i.owner_type_c_name = self.current_type_c_name;
                        break;
                    }
                    if (s.symbols.getPtr(i.name)) |sym_ptr| {
                        // Narrowed bindings shadow for typing but must not hide the `this` owner.
                        var shadowed = true;
                        if (sym_ptr.*.variable) |v| shadowed = !v.is_narrowed;
                        if (shadowed) break;
                    }
                    curr = s.parent;
                }
            }
        }
        if (!i.is_class_property) {
            if (outerMemberOwner(self, i.name, scope)) |ot| {
                const prop_name = i.name;
                const obj = try self.allocator.create(ASTNode);
                obj.* = .{
                    .line = node.line,
                    .column = node.column,
                    .resolved_type = ot,
                    .data = .{ .identifier = .{
                        .name = "this",
                        .resolved_c_name = null,
                        .is_outer_this = true,
                    } },
                };
                node.data = .{ .get_expr = .{
                    .object = obj,
                    .name = prop_name,
                    .is_safe = false,
                    .resolved_c_name = null,
                } };
                node.resolved_type = null;
                try inferGetExpr(self, node, scope, t);
                return;
            }
        }
        t.* = vs.eiwa_type.*;

        // Detect variable capture
        var curr: ?*Scope = scope;
        var captured = false;
        while (curr) |s| {
            if (s.symbols.contains(i.name)) {
                break;
            }
            if (s.is_function_boundary) {
                captured = true;
            }
            curr = s.parent;
        }

        if (captured) {
            var lookup_scope: ?*Scope = scope;
            while (lookup_scope) |s| {
                if (s.symbols.getPtr(i.name)) |sym_ptr| {
                    var sym = sym_ptr.*;
                    if (sym.variable) |v| {
                        if (v.is_mut) {
                            var new_v = v;
                            new_v.is_boxed = true;
                            sym.variable = new_v;
                            i.is_boxed = true;
                            if (v.decl_node) |decl| {
                                decl.data.var_decl.is_boxed = true;
                                retroBoxSites(decl);
                            }
                            sym_ptr.* = sym;
                        }
                        break;
                    }
                }
                lookup_scope = s.parent;
            }
        }
    } else {
        if (i.is_outer_this) {
            if (TypeChecker.outermostThisType(scope)) |ot| {
                t.* = ot.*;
                return;
            }
        }
        if (self.alias_map.get(i.name)) |c_name| {
            // `T` bound to a closed union (e.g. `fromJson<A | B>`): surface the
            // stored union so dispatch sees members, not the mangled key.
            // Keep scoped to closed unions; other bindings resolve as before.
            if (scope.lookupVariableSymbol(c_name)) |vs| {
                if (core.isClosedUnionShape(self, vs.eiwa_type)) {
                    t.* = vs.eiwa_type.*;
                    return;
                }
            }
            t.* = .{ .Custom = c_name };
            return;
        }
        if (try resolveBareEnumVariant(self, node, scope, t)) return;
        if (node.expected_type) |exp| {
            if (self.countEnumVariantOwners(exp, i.name) > 1) {
                self.reportError(node.line, node.column, "TypeError: Ambiguous enum variant '{s}': more than one expected enum owns it. Qualify explicitly (Enum.Variant).", .{i.name});
                return error.TypeError;
            }
        }
        self.reportError(node.line, node.column, "TypeError: Undeclared variable '{s}'.", .{i.name});
        return error.TypeError;
    }
}

fn resolveBareEnumVariant(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!bool {
    const want = node.data.identifier.name;
    const exp = node.expected_type orelse return false;
    const owner = self.uniqueEnumVariantOwner(exp, want) orelse return false;
    const obj = try self.allocator.create(ASTNode);
    obj.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = null,
        .data = .{ .identifier = .{ .name = owner, .resolved_c_name = null } },
    };
    node.data = .{
        .get_expr = .{
            .object = obj,
            .name = want,
            .is_safe = false,
            .resolved_c_name = null,
        },
    };
    node.resolved_type = null;
    try inferGetExpr(self, node, scope, t);
    return true;
}

/// True when `val as target` is a numeric conversion (Int <-> Double).
fn isNumericCast(val: EiwaType, target: EiwaType) bool {
    const is_num = struct {
        fn f(t: EiwaType) bool {
            return switch (t) {
                .Int, .Double => true,
                .Custom => |n| std.mem.eql(u8, n, "core_Int") or std.mem.eql(u8, n, "core_Double") or std.mem.eql(u8, n, "Int") or std.mem.eql(u8, n, "Double"),
                else => false,
            };
        }
    }.f;
    return is_num(val) and is_num(target);
}

pub fn inferAsExpr(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    const a = node.data.as_expr;
    const val_type = try self.inferNode(a.value, scope);
    const target_type = try self.resolveTypeRef(a.type_ref);

    const base_val = extractBaseType(val_type);
    const base_target = extractBaseType(target_type);

    if (base_val.* == .Custom and base_target.* == .Custom) {
        const is_upcast = self.conformsTo(base_val.Custom, base_target.Custom);
        const is_downcast = self.conformsTo(base_target.Custom, base_val.Custom);
        if (!is_upcast and !is_downcast) {
            self.reportError(node.line, node.column, "TypeError: Incompatible types for cast: cannot cast {s} to {s}.", .{ base_val.Custom, base_target.Custom });
            return error.TypeError;
        }
    } else if (base_val.* == .Pointer and (base_target.* == .Custom or base_target.* == .String)) {
        // Reinterpret a raw pointer as a `type` (memory view): the value stays a
        // pointer, but field access reads/writes at the type's C layout offsets.
        // No runtime conversion.
    } else if (base_val.* == .Custom and base_target.* == .Pointer) {
        // Reinterpret an object instance pointer as a raw Pointer (for FFI pass-through)
    } else if (isNumericCast(base_val.*, base_target.*)) {
        // Numeric cast (Int <-> Double, etc.): a real runtime conversion.
    } else {
        const is_int_to_ptr = base_val.* == .Int and base_target.* == .Pointer;
        const is_ptr_to_int = base_val.* == .Pointer and base_target.* == .Int;
        const is_compat = is_int_to_ptr or is_ptr_to_int or self.isCompatible(target_type, val_type) or (base_val.* == .Union and self.isCompatible(base_val, base_target));
        if (!is_compat) {
            self.reportError(node.line, node.column, "TypeError: Cannot cast {f} to {f}.", .{ val_type.*, target_type.* });
            return error.TypeError;
        }
    }

    t.* = target_type.*;
}

pub fn inferIsExpr(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    const i = node.data.is_expr;
    const val_type = try self.inferNode(i.value, scope);
    const target_type = try self.resolveTypeRef(i.type_ref);

    const is_compat = self.isCompatible(target_type, val_type) or self.isCompatible(val_type, target_type);
    const base_val = extractBaseType(val_type);
    const base_target = extractBaseType(target_type);
    const is_ptr_to_type_check = base_val.* == .Pointer and (base_target.* == .Custom or base_target.* == .String);
    if (!is_compat and !is_ptr_to_type_check) {
        const val_name = if (base_val.* == .Custom) base_val.Custom else @tagName(base_val.*);
        const target_name = if (base_target.* == .Custom) base_target.Custom else @tagName(base_target.*);
        self.reportError(node.line, node.column, "TypeError: Incompatible types for type check: {s} does not conform to {s}.", .{ val_name, target_name });
        return error.TypeError;
    }

    t.* = .Bool;
}

pub fn inferTernaryExpr(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    const ternary_node = node.data.ternary_expr;
    const cond_type = try self.inferNode(ternary_node.condition, scope);
    
    if (!core.isBool(cond_type)) {
        self.reportError(node.line, node.column, "TypeError: Ternary condition must be Bool, found {f}.", .{cond_type.*});
        return error.TypeError;
    }
    
    var local_then_scope: Scope = undefined;
    var local_else_scope: Scope = undefined;
    var has_then_narrow = false;
    var has_else_narrow = false;
    var then_scope: *Scope = scope;
    var else_scope: *Scope = scope;
    var then_names = ArrayList([]const u8).init(self.allocator);
    defer then_names.deinit();
    var else_names = ArrayList([]const u8).init(self.allocator);
    defer else_names.deinit();
    try core.collectThenNarrowings(ternary_node.condition, &then_names);
    try core.collectElseNarrowings(ternary_node.condition, &else_names);
    if (then_names.items.len > 0) {
        local_then_scope = Scope.init(self.allocator, scope);
        if (try self.applyNarrowings(scope, &local_then_scope, then_names.items)) {
            then_scope = &local_then_scope;
            has_then_narrow = true;
        } else {
            local_then_scope.deinit();
        }
    }
    if (else_names.items.len > 0) {
        local_else_scope = Scope.init(self.allocator, scope);
        if (try self.applyNarrowings(scope, &local_else_scope, else_names.items)) {
            else_scope = &local_else_scope;
            has_else_narrow = true;
        } else {
            local_else_scope.deinit();
        }
    }

    const then_type = try self.inferNode(ternary_node.then_branch, then_scope);
    if (has_then_narrow) local_then_scope.deinit();

    if (ternary_node.else_branch) |else_b| {
        const else_type = try self.inferNode(else_b, else_scope);
        if (has_else_narrow) local_else_scope.deinit();
        
        if (self.isCompatible(then_type, else_type)) {
            t.* = then_type.*;
        } else if (self.isCompatible(else_type, then_type)) {
            t.* = else_type.*;
        } else if (then_type.* == .Null or else_type.* == .Null) {
            const non_null = if (then_type.* == .Null) else_type else then_type;
            if (non_null.* == .Null) {
                t.* = then_type.*;
            } else if (core.isNullable(non_null)) {
                t.* = non_null.*;
            } else {
                const left_t = try self.allocator.create(EiwaType);
                left_t.* = non_null.*;
                const right_t = try self.allocator.create(EiwaType);
                right_t.* = .Null;
                t.* = .{ .Union = .{
                    .left = left_t,
                    .right = right_t,
                } };
            }
        } else {
            self.reportError(node.line, node.column, "TypeError: Ternary branches have incompatible types: {f} and {f}.", .{ then_type.*, else_type.* });
            return error.TypeError;
        }
    } else {
        // Short ternary
        if (then_type.* == .Void) {
            self.reportError(node.line, node.column, "TypeError: Short ternary positive branch cannot be Void.", .{});
            return error.TypeError;
        }
        
        if (core.isNullable(then_type)) {
            t.* = then_type.*;
        } else {
            const left_t = try self.allocator.create(EiwaType);
            left_t.* = then_type.*;
            const right_t = try self.allocator.create(EiwaType);
            right_t.* = .Null;
            t.* = .{ .Union = .{
                .left = left_t,
                .right = right_t,
            } };
        }
    }
}

pub fn inferLambdaExpr(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    const l = &node.data.lambda_expr;
    const old_props = self.current_class_props;
    const old_type_c_name = self.current_type_c_name;
    defer {
        self.current_class_props = old_props;
        self.current_type_c_name = old_type_c_name;
    }
    
    var expected_params: ?[]const *const EiwaType = null;
    var expected_receiver: ?*const EiwaType = null;
    var expected_return: ?*const EiwaType = null;
    
    if (node.expected_type) |exp| {
        const exp_base = extractBaseType(exp);
        if (exp_base.* == .Function) {
            expected_params = exp_base.Function.params;
            expected_receiver = exp_base.Function.receiver;
            expected_return = exp_base.Function.return_type;
        }
    }
    
    var receiver_scope: ?Scope = null;
    var parent_scope = scope;
    if (expected_receiver) |rec| {
        receiver_scope = Scope.init(self.allocator, scope);
        try receiver_scope.?.define("this", rec, false, false);
        
        const rec_base = extractBaseType(rec);
        if (rec_base.* == .Custom) {
            const actual_name = self.alias_map.get(rec_base.Custom) orelse rec_base.Custom;
            if (self.classes_ast.get(actual_name)) |cn| {
                const type_decl = cn.data.type_decl;
                for (type_decl.primary_constructor) |prop| {
                    if (prop.is_property) {
                        const prop_t = try self.resolveTypeRef(prop.type_ref);
                        try receiver_scope.?.define(prop.name, prop_t, prop.is_mut, false);
                    }
                }
                for (type_decl.methods) |method| {
                    if (method.data == .fun_decl) {
                        const m_decl = method.data.fun_decl;
                        var param_types = ArrayList(*const EiwaType).init(self.allocator);
                        for (m_decl.params) |p| {
                            const p_t = if (p.type_ref) |tr| try self.resolveTypeRef(tr) else try self.resolveTypeName("Void", false);
                            try param_types.append(p_t);
                        }
                        const ret_t = if (m_decl.type_ref) |tr| try self.resolveTypeRef(tr) else try self.resolveTypeName("Void", false);
                         const fn_type = try self.allocator.create(EiwaType);
                         fn_type.* = .{ .Function = .{
                             .params = try param_types.toOwnedSlice(),
                             .return_type = ret_t,
                             .c_name = m_decl.resolved_c_name orelse m_decl.name,
                             .receiver = rec,
                         } };
                        try receiver_scope.?.define(m_decl.name, fn_type, false, true);
                    }
                }
            }
        }
        parent_scope = &receiver_scope.?;
        receiver_scope.?.is_receiver_boundary = true;
    }
    
    var lambda_scope = Scope.init(self.allocator, parent_scope);
    lambda_scope.is_function_boundary = true;
    lambda_scope.is_lambda_boundary = true;
    defer lambda_scope.deinit();
    defer {
        if (receiver_scope) |*rs| {
            rs.deinit();
        }
    }
    
    var param_types = ArrayList(*const EiwaType).init(self.allocator);
    
    if (l.params.len > 0) {
        for (l.params, 0..) |p, i| {
            var p_type: *const EiwaType = undefined;
            if (p.type_ref) |tr| {
                p_type = try self.resolveTypeRef(tr);
            } else if (expected_params) |exp_ps| {
                if (i < exp_ps.len) {
                    p_type = exp_ps[i];
                } else {
                    self.reportError(node.line, node.column, "TypeError: Lambda has more parameters than expected function type.", .{});
                    return error.TypeError;
                }
            } else {
                self.reportError(node.line, node.column, "TypeError: Cannot infer parameter type without expected function type context. Please specify type for '{s}'.", .{p.name});
                return error.TypeError;
            }
            try lambda_scope.define(p.name, p_type, false, false);
            try param_types.append(p_type);
        }
    } else {
        if (expected_params) |exp_ps| {
            if (exp_ps.len == 1) {
                const it_type = exp_ps[0];
                try lambda_scope.define("it", it_type, false, false);
                try param_types.append(it_type);
            }
        }
    }
    
    var lambda_class_props = std.StringHashMap(void).init(self.allocator);
    defer lambda_class_props.deinit();
    if (expected_receiver) |rec| {
        const rec_base = extractBaseType(rec);
        if (rec_base.* == .Custom) {
            const actual_name = self.alias_map.get(rec_base.Custom) orelse rec_base.Custom;
            if (self.classes_ast.get(actual_name)) |cn| {
                const type_decl = cn.data.type_decl;
                for (type_decl.primary_constructor) |prop| {
                    if (prop.is_property) {
                        try lambda_class_props.put(prop.name, {});
                    }
                }
            }
            self.current_type_c_name = actual_name;
        }
        self.current_class_props = &lambda_class_props;
    }
    
    var body_type: *const EiwaType = undefined;
    if (l.body.len == 0) {
        const void_t = try self.allocator.create(EiwaType);
        void_t.* = .Void;
        body_type = void_t;
    } else {
        // A trailing `for`/`if`/`when` collects iff the lambda yields a value.
        const lam_need = expected_return == null or (expected_return.?).* != .Void;
        if (lam_need) markTrailingValue(l.body[l.body.len - 1], true);
        var last_t: ?*const EiwaType = null;
        for (l.body) |stmt| {
            last_t = try self.inferNode(stmt, &lambda_scope);
        }
        // A trailing `var`/`val` declaration is a statement, not a value:
        // `inferNode` returns the declared variable type via resolved_type,
        // but the declaration itself yields Void (mirrors Kotlin: `val x = 5`
        // as last line is not an implicit return).
        const last_stmt = l.body[l.body.len - 1];
        if (last_stmt.data == .var_decl) {
            const void_t = try self.allocator.create(EiwaType);
            void_t.* = .Void;
            body_type = void_t;
        } else {
            body_type = last_t.?;
        }
        // A lambda targeting `Void` (`() -> Void`) always returns Void,
        // regardless of the trailing expression value (Kotlin `Unit`
        // coercion). Without this, a trailing `val x = [...]` infers a
        // non-Void return and the backend treats the lambda as
        // value-returning, crashing on the declaration.
        if (expected_return) |exp_ret| {
            if (exp_ret.* == .Void) {
                const void_t = try self.allocator.create(EiwaType);
                void_t.* = .Void;
                body_type = void_t;
            }
        }
    }
    
    try checkLambdaBreaks(self, l.body, body_type, expected_return);

    if (expected_return) |exp_ret| {
        if (exp_ret.* != .Void and !self.isCompatible(exp_ret, body_type)) {
            self.reportError(node.line, node.column, "TypeError: Lambda return type {f} is incompatible with expected return type {f}.", .{ body_type.*, exp_ret.* });
            return error.TypeError;
        }
    }
    
    const fn_t = try self.allocator.create(EiwaType);
    fn_t.* = .{ .Function = .{
        .params = try param_types.toOwnedSlice(),
        .return_type = body_type,
        .receiver = expected_receiver,
        .c_name = "",
    } };
    t.* = fn_t.*;
}

