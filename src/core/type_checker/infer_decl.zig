const std = @import("std");
const compat = @import("../compat.zig");
const ArrayList = compat.ArrayList;
const ast = @import("../ast.zig");
const parser_mod = @import("../../frontend/parser/core.zig");
const case_checker = @import("../case_checker.zig");
const core = @import("core.zig");
const type_system = @import("../type_system.zig");
const infer_stmt_mod = @import("infer_stmt.zig");
const infer_call_mod = @import("infer_call.zig");

const ASTNode = core.ASTNode;
const TypeChecker = core.TypeChecker;
const Scope = core.Scope;
const EiwaType = core.EiwaType;

pub const std_modules = std.StaticStringMap([]const u8).initComptime(.{
    .{ "core.ei", @embedFile("../../std/core.ei") },
    .{ "io.ei", @embedFile("../../std/io.ei") },
    .{ "system.ei", @embedFile("../../std/system.ei") },
    .{ "exceptions.ei", @embedFile("../../std/exceptions.ei") },
    .{ "diagnostics.ei", @embedFile("../../std/diagnostics.ei") },
    .{ "time.ei", @embedFile("../../std/time.ei") },
    .{ "math.ei", @embedFile("../../std/math.ei") },
    .{ "fs.ei", @embedFile("../../std/fs.ei") },
    .{ "collections.ei", @embedFile("../../std/collections.ei") },
    .{ "string.ei", @embedFile("../../std/string.ei") },
    .{ "net.ei", @embedFile("../../std/net.ei") },
    .{ "http.ei", @embedFile("../../std/http.ei") },
    .{ "env.ei", @embedFile("../../std/env.ei") },
    .{ "serde.ei", @embedFile("../../std/serde.ei") },
    .{ "json.ei", @embedFile("../../std/json.ei") },
    .{ "jsonrpc.ei", @embedFile("../../std/jsonrpc.ei") },
    .{ "yaml.ei", @embedFile("../../std/yaml.ei") },
    .{ "log.ei", @embedFile("../../std/log.ei") },
    .{ "coroutines.ei", @embedFile("../../std/coroutines.ei") },
    .{ "thread.ei", @embedFile("../../std/thread.ei") },
    .{ "atomic.ei", @embedFile("../../std/atomic.ei") },
    .{ "uuid.ei", @embedFile("../../std/uuid.ei") },
    .{ "ulid.ei", @embedFile("../../std/ulid.ei") },
    .{ "random.ei", @embedFile("../../std/random.ei") },
    .{ "regex.ei", @embedFile("../../std/regex.ei") },
    .{ "process.ei", @embedFile("../../std/process.ei") },
    // --- Database layer ---
    .{ "db.ei", @embedFile("../../std/db.ei") },
    // --- Domain & Math layer ---
    .{ "money.ei", @embedFile("../../std/money.ei") },
});

pub const user_implicit_imports = &[_][]const u8{ "std.core", "std.io", "std.system", "std.exceptions", "std.env", "std.collections", "std.string", "std.time", "std.serde", "std.log", "std.coroutines", "std.thread", "std.atomic", "std.uuid", "std.ulid", "std.random", "std.regex" };
pub const core_implicit_imports = &[_][]const u8{ "std.core", "std.io", "std.system", "std.exceptions" };
pub const core_fallback_modules = &[_][]const u8{ "io.ei", "system.ei", "exceptions.ei" };

pub const auto_injected_contracts = &[_][]const u8{ "Stringable", "Equatable", "Hashable", "Annotable" };
pub const auto_injected_skills = &[_][]const u8{"Echoable"};

// Explicit imports displace transitive same-signature overloads from
// other modules; genuine overloads still coexist.
fn defineImportedOverload(self: *TypeChecker, sym: []const u8, overload: *const EiwaType, line: usize, column: usize) !void {
    if (self.global_scope.symbols.getPtr(sym)) |sym_ptr| {
        if (sym_ptr.*.overloads) |*list| {
            var i: usize = 0;
            while (i < list.items.len) {
                const existing = list.items[i];
                if (existing.* == .Function and overload.* == .Function and
                    self.isCompatible(existing, overload) and
                    !std.mem.eql(u8, existing.Function.c_name, overload.Function.c_name))
                {
                    self.reportWarning(line, column, "Import '{s}' shadows same-signature '{s}' from another module.", .{ sym, existing.Function.c_name });
                    _ = list.unmanaged.orderedRemove(i);
                    list.items = list.unmanaged.items;
                } else {
                    i += 1;
                }
            }
            for (list.items) |existing| {
                if (self.isCompatible(existing, overload)) return;
            }
            try list.append(overload);
            return;
        }
    }
    try self.global_scope.define(sym, overload, false, true);
}

// Scope entries are owned per checker; never alias another checker's
// *Symbol, or overload-list mutations leak across modules.
fn copySymbol(self: *TypeChecker, src: *const type_system.Symbol) !*type_system.Symbol {
    const out = try self.allocator.create(type_system.Symbol);
    out.* = src.*;
    if (src.overloads) |list| {
        var fresh = ArrayList(*const EiwaType).init(self.allocator);
        try fresh.appendSlice(list.items);
        out.overloads = fresh;
    }
    return out;
}

pub fn inferImportStmt(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {    _ = scope;
    if (self.pass == .validation) {
        t.* = .Void;
        return;
    }

    var i = &node.data.import_stmt;
    const dir_path = std.fs.path.dirname(self.filename) orelse ".";
    var actual_module_path: []const u8 = i.module_path;
    if (!std.mem.endsWith(u8, actual_module_path, ".ei")) {
        actual_module_path = try std.fmt.allocPrint(self.allocator, "{s}.ei", .{actual_module_path});
    }
    var mod_path: []const u8 = undefined;
    var mod_source: []const u8 = undefined;

    if (std.mem.startsWith(u8, actual_module_path, "std.")) {
        mod_path = try core.resolveModulePath(self.allocator, dir_path, actual_module_path);
        const pkg_name = mod_path[4..];

        if (std_modules.get(pkg_name)) |source| {
            mod_source = source;
        } else {
            self.reportError(node.line, node.column, "ImportError: Unknown standard library package 'std.{s}'", .{pkg_name});
            return error.ImportError;
        }
    } else {
        mod_path = try core.resolveModulePath(self.allocator, dir_path, actual_module_path);
        const case_check = case_checker.checkPathCasing(self.io, self.allocator, mod_path) catch .ok;
        switch (case_check) {
            .mismatch => |m| {
                self.reportError(node.line, node.column, "ImportError: Case mismatch in module import '{s}'. Actual file on disk is '{s}'.", .{ i.module_path, m.actual });
                return error.ImportError;
            },
            else => {},
        }
        if (self.registry == null) {
            mod_source = std.Io.Dir.cwd().readFileAlloc(self.io, mod_path, self.allocator, .limited(1024 * 1024)) catch |err| {
                self.reportError(node.line, node.column, "ImportError: Failed to read module file '{s}': {}", .{ mod_path, err });
                return error.ImportError;
            };
        }
    }

    var mod_ast: *ASTNode = undefined;
    var prefix: []const u8 = undefined;
    var tc_opt: ?*TypeChecker = null;
    var fallback_tc: TypeChecker = undefined;
    var has_fallback = false;

    if (self.registry) |reg| {
        if (reg.modules.get(mod_path)) |m| {
            mod_ast = m.ast_root;
            prefix = m.module_prefix;
            tc_opt = m.checker;
            // Guarantee the imported module has declared its signatures
            // before we copy symbols from it. Imports are now inferred during
            // the declaring_signatures pass (so object property initializers
            // can call imported functions), which means a module may be
            // imported before its own declareSignatures ran via the
            // deps-first loop. The status guard makes this idempotent.
            // Circular case: implicit std imports make modules like
            // std.coroutines and std.math mutually recursive. If the module
            // is mid-declaration, defer this import to the resolveImports
            // pass (which re-infers every import) instead of failing on
            // symbols that simply have not been declared yet.
            if (m.checker.status == .declaring_types or m.checker.status == .declaring_signatures) {
                t.* = .Void;
                return;
            }
            try m.checker.declareSignatures(m.ast_root);
        } else {
            self.reportError(node.line, node.column, "ImportError: Module '{s}' not found in registry.", .{mod_path});
            return error.ImportError;
        }
    } else {
        var p = parser_mod.Parser.init(self.allocator, mod_source);
        mod_ast = try p.parse();

        const basename = std.fs.path.basename(mod_path);
        const ext_idx = std.mem.lastIndexOf(u8, basename, ".") orelse basename.len;
        prefix = basename[0..ext_idx];

        fallback_tc = TypeChecker.init(self.allocator, mod_source, mod_path);
        fallback_tc.module_prefix = prefix;
        fallback_tc.is_test_mode = self.is_test_mode;
        try fallback_tc.validate(mod_ast);
        tc_opt = &fallback_tc;
        has_fallback = true;
    }
    i.module_ast = mod_ast;
    const tc = tc_opt.?;

    if (i.destructured.len == 0) {
        // Non-destructured imports only re-export symbols declared in the module
        // itself (ADR 26) — transitively imported symbols do not leak.
        var public_targets = std.StringHashMap(void).init(self.allocator);
        defer public_targets.deinit();
        try core.collectPublicAliasTargets(tc, &public_targets);
        var it = tc.global_scope.symbols.iterator();
        while (it.next()) |entry| {
            if (!public_targets.contains(entry.key_ptr.*)) continue;
            if (self.local_symbols.contains(entry.key_ptr.*)) continue;
            try self.global_scope.symbols.put(entry.key_ptr.*, try copySymbol(self, entry.value_ptr.*));
        }
        var alias_it = tc.alias_map.iterator();
        while (alias_it.next()) |entry| {
            if (!tc.local_symbols.contains(entry.key_ptr.*)) continue;
            if (self.local_symbols.contains(entry.key_ptr.*)) continue;
            try self.alias_map.put(entry.key_ptr.*, entry.value_ptr.*);
        }
        var gen_fn_it = tc.generic_functions_ast.iterator();
        while (gen_fn_it.next()) |entry| {
            if (!tc.local_symbols.contains(entry.key_ptr.*)) continue;
            const gop = try self.generic_functions_ast.getOrPut(entry.key_ptr.*);
            if (!gop.found_existing) {
                gop.value_ptr.* = ArrayList(*ASTNode).init(self.allocator);
            }
            try gop.value_ptr.appendSlice(entry.value_ptr.items);
        }
        var class_ast_it = tc.classes_ast.iterator();
        while (class_ast_it.next()) |entry| {
            try self.classes_ast.put(entry.key_ptr.*, entry.value_ptr.*);
        }
        var contract_ast_it = tc.contracts_ast.iterator();
        while (contract_ast_it.next()) |entry| {
            try self.contracts_ast.put(entry.key_ptr.*, entry.value_ptr.*);
        }
        var skill_ast_it = tc.skills_ast.iterator();
        while (skill_ast_it.next()) |entry| {
            try self.skills_ast.put(entry.key_ptr.*, entry.value_ptr.*);
        }
        var object_ast_it = tc.objects_ast.iterator();
        while (object_ast_it.next()) |entry| {
            try self.objects_ast.put(entry.key_ptr.*, entry.value_ptr.*);
        }
        var ext_it = tc.extension_functions.iterator();
        while (ext_it.next()) |entry| {
            try self.imported_extension_names.put(entry.key_ptr.*, {});
        }
    } else {
        for (i.destructured) |sym| {
            if (self.local_symbols.contains(sym)) {
                self.reportError(node.line, node.column, "TypeError: Imported name '{s}' conflicts with a declaration in this module. Alias the import or rename the declaration.", .{sym});
                return error.TypeError;
            }
            var found = false;

            if (tc.alias_map.get(sym)) |aliased_name| {
                try self.alias_map.put(sym, aliased_name);
            } else if (prefix.len > 0) {
                const aliased_name = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ prefix, sym });
                try self.alias_map.put(sym, aliased_name);
            }

            if (tc.global_scope.lookupFunctions(sym)) |overloads| {
                for (overloads) |overload| {
                    try defineImportedOverload(self, sym, overload, node.line, node.column);
                }
                found = true;
            } else if (tc.global_scope.lookupVariable(sym)) |variable| {
                try self.global_scope.define(sym, variable, false, false);
                found = true;
            } else if (tc.generic_functions_ast.get(sym)) |list| {
                // Generic functions are not in global_scope; importing one
                // makes it visible to lookupGenericFunction locally.
                const gop = try self.generic_functions_ast.getOrPut(sym);
                if (!gop.found_existing) {
                    gop.value_ptr.* = ArrayList(*ASTNode).init(self.allocator);
                }
                try gop.value_ptr.appendSlice(list.items);
                found = true;
            }

            // Extension functions: importing the name makes the module's
            if (tc.extension_functions.contains(sym)) {
                try self.imported_extension_names.put(sym, {});
                found = true;
            }

            const lookup_sym = tc.alias_map.get(sym) orelse sym;
            if (tc.classes_ast.get(lookup_sym)) |class_node| {
                try self.classes_ast.put(lookup_sym, class_node);
                if (prefix.len > 0) {
                    try self.classes_ast.put(sym, class_node);
                }
                found = true;
            } else if (tc.contracts_ast.get(lookup_sym)) |contract_node| {
                try self.contracts_ast.put(lookup_sym, contract_node);
                if (prefix.len > 0) {
                    try self.contracts_ast.put(sym, contract_node);
                }
                found = true;
            } else if (tc.skills_ast.get(lookup_sym)) |skill_node| {
                try self.skills_ast.put(lookup_sym, skill_node);
                if (prefix.len > 0) {
                    try self.skills_ast.put(sym, skill_node);
                }
                found = true;
            } else if (tc.objects_ast.get(lookup_sym)) |obj_node| {
                try self.objects_ast.put(lookup_sym, obj_node);
                if (prefix.len > 0) {
                    try self.objects_ast.put(sym, obj_node);
                }
                found = true;
            } else if (tc.libs_ast.get(lookup_sym) orelse (if (tc.libs_ast.get(sym)) |ln| ln else null)) |lib_node| {
                try self.libs_ast.put(lookup_sym, lib_node);
                if (prefix.len > 0) {
                    try self.libs_ast.put(sym, lib_node);
                }
                try self.lib_symbols.put(sym, {});
                try self.lib_symbols.put(lookup_sym, {});
                const l = lib_node.data.lib_decl;
                for (l.functions) |func| {
                    const f = &func.data.fun_decl;
                    const full_name1 = try std.fmt.allocPrint(self.allocator, "{s}.{s}", .{ sym, f.name });
                    const full_name2 = try std.fmt.allocPrint(self.allocator, "{s}.{s}", .{ lookup_sym, f.name });
                    if (tc.global_scope.lookupFunctions(full_name1) orelse tc.global_scope.lookupFunctions(full_name2)) |overloads| {
                        for (overloads) |ov| {
                            try self.global_scope.define(full_name1, ov, false, true);
                            if (!std.mem.eql(u8, full_name1, full_name2)) {
                                try self.global_scope.define(full_name2, ov, false, true);
                            }
                        }
                    }
                    if (tc.alias_map.get(full_name1) orelse tc.alias_map.get(full_name2)) |aliased| {
                        try self.alias_map.put(full_name1, aliased);
                        if (!std.mem.eql(u8, full_name1, full_name2)) {
                            try self.alias_map.put(full_name2, aliased);
                        }
                    }
                }
                found = true;
            }

            if (!found) {
                for (mod_ast.data.program.statements) |stmt| {
                    if (stmt.data == .type_decl) {
                        if (std.mem.eql(u8, stmt.data.type_decl.name, sym)) {
                            found = true;
                            break;
                        }
                    } else if (stmt.data == .contract_decl) {
                        if (std.mem.eql(u8, stmt.data.contract_decl.name, sym)) {
                            found = true;
                            break;
                        }
                    } else if (stmt.data == .skill_decl) {
                        if (std.mem.eql(u8, stmt.data.skill_decl.name, sym)) {
                            found = true;
                            break;
                        }
                    } else if (stmt.data == .object_decl) {
                        if (stmt.data.object_decl.name) |oname| {
                            if (std.mem.eql(u8, oname, sym)) {
                                found = true;
                                break;
                            }
                        }
                    } else if (stmt.data == .lib_decl) {
                        if (std.mem.eql(u8, stmt.data.lib_decl.name, sym)) {
                            found = true;
                            break;
                        }
                    }
                }
            }

            if (!found and (std.mem.endsWith(u8, mod_path, "core") or std.mem.endsWith(u8, mod_path, "core.ei")) and self.registry != null) {
                var mod_it = self.registry.?.modules.iterator();
                while (mod_it.next()) |entry| {
                    const k = entry.key_ptr.*;
                    var is_fb = false;
                    for (core_fallback_modules) |fb_name| {
                        if (std.mem.endsWith(u8, k, fb_name)) {
                            is_fb = true;
                            break;
                        }
                    }
                    if (is_fb) {
                        const fb_tc = entry.value_ptr.checker;
                        if (!fb_tc.local_symbols.contains(sym)) continue;
                        const fb_prefix = fb_tc.module_prefix orelse "";
                        if (fb_tc.global_scope.lookupFunctions(sym)) |overloads| {
                            for (overloads) |overload| {
                                try self.global_scope.define(sym, overload, false, true);
                            }
                            if (fb_prefix.len > 0) {
                                const aliased_name = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ fb_prefix, sym });
                                try self.alias_map.put(sym, aliased_name);
                            }
                            found = true;
                            break;
                        } else if (fb_tc.global_scope.lookupVariable(sym)) |variable| {
                            try self.global_scope.define(sym, variable, false, false);
                            if (fb_prefix.len > 0) {
                                const aliased_name = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ fb_prefix, sym });
                                try self.alias_map.put(sym, aliased_name);
                            }
                            found = true;
                            break;
                        } else if (fb_tc.global_scope.symbols.get(sym)) |sym_info| {
                            if (sym_info.variable) |vs| {
                                _ = self.global_scope.define(sym, vs.eiwa_type, false, false) catch {};
                            }
                            if (fb_prefix.len > 0) {
                                const aliased_name = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ fb_prefix, sym });
                                try self.alias_map.put(sym, aliased_name);
                            }
                            var c_it = fb_tc.classes_ast.iterator();
                            while (c_it.next()) |ce| {
                                try self.classes_ast.put(ce.key_ptr.*, ce.value_ptr.*);
                            }
                            var ct_it = fb_tc.contracts_ast.iterator();
                            while (ct_it.next()) |cte| {
                                try self.contracts_ast.put(cte.key_ptr.*, cte.value_ptr.*);
                            }
                            found = true;
                            break;
                        }
                    }
                }
            }

            if (!found) {
                self.reportError(node.line, node.column, "ImportError: Symbol '{s}' not found in module '{s}'.", .{ sym, mod_path });
                return error.ImportError;
            }
        }

        var class_ast_it = tc.classes_ast.iterator();
        while (class_ast_it.next()) |entry| {
            try self.classes_ast.put(entry.key_ptr.*, entry.value_ptr.*);
        }
        var contract_ast_it2 = tc.contracts_ast.iterator();
        while (contract_ast_it2.next()) |entry| {
            try self.contracts_ast.put(entry.key_ptr.*, entry.value_ptr.*);
        }
        var skill_ast_it2 = tc.skills_ast.iterator();
        while (skill_ast_it2.next()) |entry| {
            try self.skills_ast.put(entry.key_ptr.*, entry.value_ptr.*);
        }
        var object_ast_it = tc.objects_ast.iterator();
        while (object_ast_it.next()) |entry| {
            try self.objects_ast.put(entry.key_ptr.*, entry.value_ptr.*);
        }
        var lib_ast_it2 = tc.libs_ast.iterator();
        while (lib_ast_it2.next()) |entry| {
            try self.libs_ast.put(entry.key_ptr.*, entry.value_ptr.*);
        }
        // Also register generic template symbols so that method bodies referencing
        // sibling classes (e.g. List.mut() returns MutableList) can resolve them.
        var alias_it2 = tc.alias_map.iterator();
        while (alias_it2.next()) |entry| {
            if (self.local_symbols.contains(entry.key_ptr.*)) continue;
            if (!self.alias_map.contains(entry.key_ptr.*)) {
                try self.alias_map.put(entry.key_ptr.*, entry.value_ptr.*);
            }
        }
        var sym_it = tc.global_scope.symbols.iterator();
        while (sym_it.next()) |entry| {
            if (self.local_symbols.contains(entry.key_ptr.*)) continue;
            if (!self.global_scope.symbols.contains(entry.key_ptr.*)) {
                try self.global_scope.symbols.put(entry.key_ptr.*, try copySymbol(self, entry.value_ptr.*));
            }
        }
    }

    var fun_ast_it = tc.functions_ast.iterator();
    while (fun_ast_it.next()) |entry| {
        try self.functions_ast.put(entry.key_ptr.*, entry.value_ptr.*);
    }

    if (has_fallback) {
        fallback_tc.deinit();
    }

    t.* = .Void;
}

const ReturnScan = struct {
    found: bool = false,
};

fn returnScanEnter(ctx: *ReturnScan, node: *ASTNode) anyerror!core.VisitAction {
    if (node.data == .return_stmt) {
        ctx.found = true;
        return .stop;
    }
    return .recurse;
}

fn hasReturnStmt(node: *ASTNode) anyerror!bool {
    var ctx = ReturnScan{};
    _ = try core.visitEachNode(node, &ctx, returnScanEnter);
    return ctx.found;
}

pub fn inferTypeDecl(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    var c = &node.data.type_decl;
    if (!self.matchesTarget(c.platform_targets)) {
        t.* = .Void;
        return;
    }
    if (c.resolved_c_name == null) {
        if (self.module_prefix) |prefix| {
            c.resolved_c_name = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ prefix, c.name });
            if (!std.mem.eql(u8, c.name, "Int") and !std.mem.eql(u8, c.name, "Bool") and !std.mem.eql(u8, c.name, "Pointer")) {
                try self.alias_map.put(c.name, c.resolved_c_name.?);
            }
        } else {
            c.resolved_c_name = c.name;
        }
    }
    const actual_c_name = c.resolved_c_name.?;
    const class_type = try self.allocator.create(EiwaType);
    if (std.mem.eql(u8, c.name, "Int")) {
        class_type.* = .Int;
    } else if (std.mem.eql(u8, c.name, "Bool")) {
        class_type.* = .Bool;
    } else if (std.mem.eql(u8, c.name, "String")) {
        class_type.* = .String;
    } else if (std.mem.eql(u8, c.name, "Pointer")) {
        class_type.* = .{ .Pointer = try self.allocator.create(EiwaType) };
        @constCast(class_type.Pointer).* = .Void;
    } else {
        class_type.* = .{ .Custom = actual_c_name };
    }
    try scope.define(c.name, class_type, false, false);
    if (!std.mem.eql(u8, c.name, actual_c_name)) {
        try scope.define(actual_c_name, class_type, false, false);
    }

    try self.classes_ast.put(actual_c_name, node);

    // Generic Templates are not deeply inferred nor compiled directly.
    // They wait to be monomorphized when instantiated.
    if (c.generic_params.len > 0) {
        t.* = .Void;
        return;
    }

    try injectAutoContractsAndSkills(self, c);

    // Compose skills exactly once (mutates c.methods)
    if (!c.skills_composed) {
        c.skills_composed = true;
        try composeSkills(self, node, c);
    }

    if (!c.serde_generated) {
        c.serde_generated = true;
        try generateDefaultToString(self, node, c);
        try generateDefaultHashCode(self, node, c);
        try generateDefaultEquals(self, node, c);
        try generateSerdeFields(self, node, c);
        try generateSerdeDeserialize(self, node, c);
        try generateAnnotMethods(self, node, c);
    }

    var class_scope = Scope.init(self.allocator, scope);
    defer class_scope.deinit();
    try class_scope.define("this", class_type, false, false);

    var class_props = std.StringHashMap(void).init(self.allocator);
    defer class_props.deinit();
    const old_props = self.current_class_props;
    self.current_class_props = &class_props;
    defer self.current_class_props = old_props;

    const old_type_c_name = self.current_type_c_name;
    self.current_type_c_name = actual_c_name;
    defer self.current_type_c_name = old_type_c_name;

    const old_class_name = self.current_class_name;
    self.current_class_name = actual_c_name;
    defer self.current_class_name = old_class_name;

    var ctor_scope = Scope.init(self.allocator, scope);
    defer ctor_scope.deinit();

    for (c.primary_constructor) |*prop| {
        // NOTE: resolved_type persists across passes, so only wrap once.
        const needs_wrap = prop.is_varargs and prop.resolved_type == null;
        var param_type = prop.resolved_type orelse try self.resolveTypeRef(prop.type_ref);
        // Varargs (`T...`): the body sees and stores a `List<T>`.
        if (needs_wrap) {
            param_type = try self.makeListType(param_type, node.line, node.column);
        }
        prop.resolved_type = param_type;

        if (prop.initializer) |init_node| {
            if (self.pass == .validation) {
                const cloned_init = try self.cloneNode(init_node);
                cloned_init.expected_type = param_type;
                const init_type = try self.inferNode(cloned_init, &ctor_scope);
                if (!self.isCompatible(param_type, init_type)) {
                    self.reportError(node.line, node.column, "TypeError: Default value type {f} is incompatible with property type {f}.", .{ init_type.*, param_type.* });
                    return error.TypeError;
                }
            }
        }

        try ctor_scope.define(prop.name, param_type, prop.is_mut, false);
        if (prop.is_property) {
            try class_props.put(prop.name, {});
            try class_scope.define(prop.name, param_type, prop.is_mut, false);
        }
    }

    // Body fields (`var`/`val` declared in the type body, outside the primary
    // constructor). They are NOT constructor args: their initializers run at
    // construction time. Resolve types, validate initializers (with `this` in
    // scope, so an initializer can reference other fields), and register them
    // as class properties so `this.x`/`x` resolve inside methods.
    for (c.body_fields) |*prop| {
        const bf_type = prop.resolved_type orelse try self.resolveTypeRef(prop.type_ref);
        prop.resolved_type = bf_type;

        if (self.pass == .validation) {
            if (prop.initializer) |init_node| {
                // Infer the ORIGINAL node in-place (not a clone): the emitter
                // evaluates `prop.initializer` directly in the ctor, so it needs
                // resolved types on the actual AST nodes (`this.x` lookups etc).
                init_node.expected_type = bf_type;
                const init_type = try self.inferNode(init_node, &class_scope);
                if (!self.isCompatible(bf_type, init_type)) {
                    self.reportError(node.line, node.column, "TypeError: Body field initializer type {f} is incompatible with property type {f}.", .{ init_type.*, bf_type });
                    return error.TypeError;
                }
            }
        }

        try class_props.put(prop.name, {});
        try class_scope.define(prop.name, bf_type, prop.is_mut, false);
    }

    const old_class_methods = self.current_class_methods;
    self.current_class_methods = c.methods;
    defer self.current_class_methods = old_class_methods;

    // Pre-register method signatures in class_scope for sibling/forward method calls without this.
    for (c.methods) |method| {
        if (method.data == .fun_decl) {
            const m = &method.data.fun_decl;
            if (m.generic_params.len > 0) continue;
            var param_types = ArrayList(*const EiwaType).init(self.allocator);
            for (m.params) |p| {
                const p_t = if (p.type_ref) |tr| self.resolveTypeRef(tr) catch try self.resolveTypeName("Void", false) else try self.resolveTypeName("Void", false);
                try param_types.append(p_t);
            }
            const ret_t = if (m.type_ref) |tr| self.resolveTypeRef(tr) catch try self.resolveTypeName("Void", false) else try self.resolveTypeName("Void", false);

            var method_count: usize = 0;
            for (c.methods) |other_m| {
                if (other_m.data == .fun_decl and std.mem.eql(u8, other_m.data.fun_decl.name, m.name)) {
                    method_count += 1;
                }
            }

            var mangled = ArrayList(u8).init(self.allocator);
            try mangled.writer().print("{s}_{s}", .{ actual_c_name, m.name });
            if (method_count > 1) {
                for (param_types.items) |pt| {
                    try mangled.appendSlice("_");
                    try pt.formatSafe(mangled.writer());
                }
            }
            const m_c_name = try mangled.toOwnedSlice();
            m.resolved_c_name = m_c_name;
            if (self.functions_ast.get(m_c_name) == null) {
                try self.functions_ast.put(m_c_name, method);
            }

            const fn_type = try self.allocator.create(EiwaType);
            fn_type.* = .{ .Function = .{
                .params = try param_types.toOwnedSlice(),
                .return_type = ret_t,
                .c_name = m_c_name,
                .receiver = class_type,
            } };
            method.resolved_type = fn_type;
            try class_scope.define(m.name, fn_type, false, true);
        }
    }

    // Methods
    for (c.methods) |method| {
        if (method.data == .fun_decl) {
            const m_name = method.data.fun_decl.name;
            const is_operator = std.mem.eql(u8, m_name, "plus") or
                std.mem.eql(u8, m_name, "minus") or
                std.mem.eql(u8, m_name, "star") or
                std.mem.eql(u8, m_name, "slash") or
                std.mem.eql(u8, m_name, "rem");
            if (is_operator) {
                var has_operator_mod = false;
                for (method.data.fun_decl.modifiers) |mod| {
                    if (mod == .kw_operator) {
                        has_operator_mod = true;
                        break;
                    }
                }
                if (!has_operator_mod) {
                    self.reportError(method.line, method.column, "TypeError: Method '{s}' must be marked with the 'operator' modifier.", .{m_name});
                    return error.TypeError;
                }
            }
        }
        _ = try self.inferNode(method, &class_scope);
    }

    if (c.init_blocks.len > 1) {
        const dup = c.init_blocks[1];
        self.reportError(dup.line, dup.column, "TypeError: Only one init {{}} block is allowed per type.", .{});
        return error.TypeError;
    }
    for (c.init_blocks) |init_node| {
        if (init_node.data != .init_decl) continue;
        if (try hasReturnStmt(init_node)) {
            self.reportError(init_node.line, init_node.column, "TypeError: 'return' is not allowed in type init {{}}.", .{});
            return error.TypeError;
        }
        const ib = init_node.data.init_decl.body;
        if (ib.data == .block) {
            for (ib.data.block.statements) |s| {
                _ = try self.inferNode(s, &class_scope);
            }
        } else {
            _ = try self.inferNode(ib, &class_scope);
        }
    }

    // Contract conformance is validated after method inference so expression-body
    // implementations have their return types resolved.
    try validateContracts(self, node, c);
    t.* = .Void;
}

fn substituteSkillTypeRef(self: *TypeChecker, tr: *const ast.ASTTypeRef, params: []const []const u8, self_ref: *const ast.ASTTypeRef) anyerror!*const ast.ASTTypeRef {
    const out = try self.allocator.create(ast.ASTTypeRef);
    out.* = tr.*;
    out.resolved_type = null;
    if (!tr.is_function and tr.generic_args.len == 0) {
        for (params) |p| {
            if (std.mem.eql(u8, tr.name, p)) {
                const was_nullable = tr.is_nullable;
                out.* = self_ref.*;
                out.is_nullable = was_nullable;
                return out;
            }
        }
    }
    if (tr.generic_args.len > 0) {
        const args = try self.allocator.alloc(*const ast.ASTTypeRef, tr.generic_args.len);
        for (tr.generic_args, 0..) |a, i| {
            args[i] = try substituteSkillTypeRef(self, a, params, self_ref);
        }
        out.generic_args = args;
    }
    if (tr.return_type) |rt| {
        out.return_type = try substituteSkillTypeRef(self, rt, params, self_ref);
    }
    if (tr.receiver_type) |rt| {
        out.receiver_type = try substituteSkillTypeRef(self, rt, params, self_ref);
    }
    if (tr.union_types.len > 0) {
        const uts = try self.allocator.alloc(*const ast.ASTTypeRef, tr.union_types.len);
        for (tr.union_types, 0..) |u, i| {
            uts[i] = try substituteSkillTypeRef(self, u, params, self_ref);
        }
        out.union_types = uts;
    }
    return out;
}

fn bindSkillGenericParams(self: *TypeChecker, cloned: *ASTNode, orig: *ASTNode, skill_params: []const []const u8, c: anytype) anyerror!void {
    if (skill_params.len == 0) return;
    const c_name_str = if (@hasField(@TypeOf(c.*), "name")) (if (@typeInfo(@TypeOf(c.name)) == .optional) (c.name orelse "object") else c.name) else "object";
    const self_ref = try self.allocator.create(ast.ASTTypeRef);
    self_ref.* = .{
        .name = c_name_str,
        .generic_args = &.{},
        .is_array = false,
        .is_nullable = false,
    };
    if (@hasField(@TypeOf(c.*), "generic_params") and c.generic_params.len > 0) {
        const g_args = try self.allocator.alloc(*const ast.ASTTypeRef, c.generic_params.len);
        for (c.generic_params, 0..) |gp, i| {
            const gp_ref = try self.allocator.create(ast.ASTTypeRef);
            gp_ref.* = .{ .name = gp, .generic_args = &.{}, .is_array = false, .is_nullable = false };
            g_args[i] = gp_ref;
        }
        self_ref.generic_args = g_args;
    }
    // Build substituted refs from the ORIGINAL skill method refs: cloneTypeRef
    // applies alias_map rewrites (e.g. stale T -> Int), so the clone's refs can
    // no longer be matched against the skill's generic param names.
    const om = &orig.data.fun_decl;
    var m = &cloned.data.fun_decl;
    if (om.type_ref) |tr| {
        m.type_ref = try substituteSkillTypeRef(self, tr, skill_params, self_ref);
    }
    for (om.params, 0..) |op, i| {
        if (op.type_ref) |tr| {
            m.params[i].type_ref = try substituteSkillTypeRef(self, tr, skill_params, self_ref);
        }
    }
}

fn composeSkills(self: *TypeChecker, node: *ASTNode, c: anytype) anyerror!void {
    if (c.skills.len == 0) return;

    var final_methods = ArrayList(*ASTNode).init(self.allocator);
    var provided = std.StringHashMap([]const u8).init(self.allocator);

    const initial_methods = if (@hasField(@TypeOf(c.*), "methods")) c.methods else c.members;
    for (initial_methods) |m| {
        try final_methods.append(m);
        if (m.data == .fun_decl) {
            try provided.put(m.data.fun_decl.name, "");
        }
    }

    for (c.skills) |skill_src_name| {
        const skill_actual = self.alias_map.get(skill_src_name) orelse skill_src_name;
        var skill_node_opt = self.skills_ast.get(skill_actual);
        if (skill_node_opt == null and self.registry != null) {
            var mod_it = self.registry.?.modules.iterator();
            while (mod_it.next()) |entry| {
                const reg_actual = entry.value_ptr.checker.alias_map.get(skill_src_name) orelse skill_actual;
                if (entry.value_ptr.checker.skills_ast.get(reg_actual)) |sn| {
                    skill_node_opt = sn;
                    break;
                }
            }
        }
        const skill_node = skill_node_opt orelse {
            self.reportError(node.line, node.column, "TypeError: Skill '{s}' not found.", .{skill_src_name});
            return error.TypeError;
        };
        const s = skill_node.data.skill_decl;

        // A type may compose a skill only if it implements every required contract.
        for (s.required_contracts) |req| {
            const req_actual = self.alias_map.get(req) orelse req;
            var found = false;
            for (c.contracts) |tc| {
                const tc_actual = self.alias_map.get(tc) orelse tc;
                if (std.mem.eql(u8, tc_actual, req_actual)) {
                    found = true;
                    break;
                }
            }
            if (!found) {
                const c_name = if (@hasField(@TypeOf(c.*), "name")) (if (@typeInfo(@TypeOf(c.name)) == .optional) (c.name orelse "object") else c.name) else "object";
                self.reportError(node.line, node.column, "Skill '{s}' requires contract '{s}'.\nType '{s}' does not implement it.", .{ s.name, req, c_name });
                return error.TypeError;
            }
        }

        for (s.methods) |m| {
            if (m.data != .fun_decl) continue;
            const fname = m.data.fun_decl.name;
            if (provided.get(fname)) |other_skill| {
                if (std.mem.eql(u8, other_skill, s.name)) {
                    // Same skill overloading a method name — allowed!
                    const cloned = try self.cloneNode(m);
                    @constCast(&cloned.data.fun_decl).from_skill = true;
                    try bindSkillGenericParams(self, cloned, m, s.generic_params, c);
                    try final_methods.append(cloned);
                } else if (other_skill.len == 0) {
                    // Type implements it explicitly — skill version stays available qualified.
                    const renamed = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ s.name, fname });
                    const cloned = try self.cloneNode(m);
                    @constCast(&cloned.data.fun_decl).name = renamed;
                    @constCast(&cloned.data.fun_decl).from_skill = true;
                    try bindSkillGenericParams(self, cloned, m, s.generic_params, c);
                    try final_methods.append(cloned);
                } else {
                    // Two skills provide the same member without an explicit resolution.
                    const c_name = if (@hasField(@TypeOf(c.*), "name")) (if (@typeInfo(@TypeOf(c.name)) == .optional) (c.name orelse "object") else c.name) else "object";
                    self.reportError(m.line, m.column, "TypeError: Ambiguous member '{s}' from skills '{s}' and '{s}'. Resolve it explicitly in type '{s}' with 'implement fun {s}'.", .{ fname, other_skill, s.name, c_name, fname });
                    return error.TypeError;
                }
            } else {
                try provided.put(fname, s.name);
                const cloned = try self.cloneNode(m);
                @constCast(&cloned.data.fun_decl).from_skill = true;
                try bindSkillGenericParams(self, cloned, m, s.generic_params, c);
                try final_methods.append(cloned);
            }
        }
    }

    if (@hasField(@TypeOf(c.*), "methods")) {
        c.methods = try final_methods.toOwnedSlice();
    } else {
        c.members = try final_methods.toOwnedSlice();
    }
}

fn validateContracts(self: *TypeChecker, node: *ASTNode, c: anytype) anyerror!void {
    const c_name_str = if (@hasField(@TypeOf(c.*), "name")) (if (@typeInfo(@TypeOf(c.name)) == .optional) (c.name orelse "object") else c.name) else "object";
    for (c.contracts) |contract_src_name| {
        const contract_actual = self.alias_map.get(contract_src_name) orelse contract_src_name;
        const contract_node = self.contracts_ast.get(contract_actual) orelse {
            self.reportError(node.line, node.column, "TypeError: Contract '{s}' not found.", .{contract_src_name});
            return error.TypeError;
        };
        const cd = contract_node.data.contract_decl;

        for (cd.methods) |cm| {
            if (cm.data != .fun_decl) continue;
            const cm_name = cm.data.fun_decl.name;

            var found: ?*ASTNode = null;
            var from_skill = false;
            const c_methods = if (@hasField(@TypeOf(c.*), "methods")) c.methods else c.members;
            for (c_methods) |m| {
                if (m.data != .fun_decl) continue;
                if (std.mem.eql(u8, m.data.fun_decl.name, cm_name)) {
                    found = m;
                    // Methods cloned from skills carry no 'implement' requirement.
                    for (c.skills) |skill_src| {
                        const skill_actual = self.alias_map.get(skill_src) orelse skill_src;
                        if (self.skills_ast.get(skill_actual)) |sn| {
                            for (sn.data.skill_decl.methods) |sm| {
                                if (sm.data == .fun_decl and std.mem.eql(u8, sm.data.fun_decl.name, cm_name)) {
                                    from_skill = true;
                                    break;
                                }
                            }
                        }
                    }
                    break;
                }
            }

            if (found == null) {
                self.reportError(node.line, node.column, "TypeError: Type '{s}' does not implement method '{s}' required by contract '{s}'.", .{ c_name_str, cm_name, cd.name });
                return error.TypeError;
            }

            const m = found.?;
            if (!from_skill) {
                var has_implement = false;
                for (m.data.fun_decl.modifiers) |mod| {
                    if (mod == .kw_implement) {
                        has_implement = true;
                        break;
                    }
                }
                if (!has_implement) {
                    self.reportError(m.line, m.column, "TypeError: Method '{s}' in type '{s}' implements contract '{s}', but is missing the mandatory 'implement' modifier.", .{ cm_name, c_name_str, cd.name });
                    return error.TypeError;
                }
            }

            if (m.data.fun_decl.params.len != cm.data.fun_decl.params.len) {
                self.reportError(m.line, m.column, "TypeError: Method '{s}' does not match the signature of contract '{s}'.", .{ cm_name, cd.name });
                return error.TypeError;
            }

            // Return type compatibility (Void if omitted on either side)
            const contract_ret = if (cm.data.fun_decl.type_ref) |tr| try self.resolveTypeRef(tr) else blk: {
                const v = try self.allocator.create(EiwaType);
                v.* = .Void;
                break :blk v;
            };
            const impl_ret = if (m.data.fun_decl.type_ref) |tr| try self.resolveTypeRef(tr) else blk: {
                if (m.data.fun_decl.is_expr_body) {
                    if (m.data.fun_decl.body.resolved_type) |bt| {
                        break :blk bt;
                    }
                    // Body not inferred yet — skip the check for now.
                    break :blk contract_ret;
                }
                const v = try self.allocator.create(EiwaType);
                v.* = .Void;
                break :blk v;
            };

            // Skip return type check if contract return type is a generic param
            var skip_ret_check = false;
            if (contract_ret.* == .Custom and cd.generic_params.len > 0) {
                for (cd.generic_params) |gp| {
                    if (std.mem.eql(u8, gp, contract_ret.Custom)) {
                        skip_ret_check = true;
                        break;
                    }
                }
            }
            if (!skip_ret_check and !self.isCompatible(contract_ret, impl_ret)) {
                self.reportError(m.line, m.column, "TypeError: Method '{s}' returns {f} but contract '{s}' requires {f}.", .{ cm_name, impl_ret.*, cd.name, contract_ret.* });
                return error.TypeError;
            }
        }
    }

    // Reverse validation: every method marked with 'implement' must belong to an implemented contract or skill ambiguity resolution.
    const all_c_methods = if (@hasField(@TypeOf(c.*), "methods")) c.methods else c.members;
    for (all_c_methods) |method| {
        if (method.data != .fun_decl) continue;
        const m = &method.data.fun_decl;
        var has_implement = false;
        for (m.modifiers) |mod| {
            if (mod == .kw_implement) {
                has_implement = true;
                break;
            }
        }
        if (has_implement) {
            var is_valid_contract_method = false;

            // 1. Check against all contracts in c.contracts
            for (c.contracts) |contract_src_name| {
                const contract_actual = self.alias_map.get(contract_src_name) orelse contract_src_name;
                var contract_node_opt = self.contracts_ast.get(contract_actual);
                if (contract_node_opt == null and self.registry != null) {
                    var mod_it = self.registry.?.modules.iterator();
                    while (mod_it.next()) |entry| {
                        const reg_actual = entry.value_ptr.checker.alias_map.get(contract_src_name) orelse contract_actual;
                        if (entry.value_ptr.checker.contracts_ast.get(reg_actual)) |cn| {
                            contract_node_opt = cn;
                            break;
                        }
                    }
                }
                if (contract_node_opt) |contract_node| {
                    const cd = contract_node.data.contract_decl;
                    for (cd.methods) |cm| {
                        if (cm.data == .fun_decl and std.mem.eql(u8, cm.data.fun_decl.name, m.name)) {
                            is_valid_contract_method = true;
                            break;
                        }
                    }
                }
                if (is_valid_contract_method) break;
            }

            // 2. Check if it is a skill member collision disambiguation (e.g. SkillName_methodName)
            if (!is_valid_contract_method) {
                for (c.skills) |skill_src| {
                    const skill_actual = self.alias_map.get(skill_src) orelse skill_src;
                    if (self.skills_ast.get(skill_actual)) |sn| {
                        for (sn.data.skill_decl.methods) |sm| {
                            if (sm.data == .fun_decl and std.mem.eql(u8, sm.data.fun_decl.name, m.name)) {
                                is_valid_contract_method = true;
                                break;
                            }
                        }
                    }
                    if (is_valid_contract_method) break;
                }
            }

            if (!is_valid_contract_method) {
                self.reportError(method.line, method.column, "TypeError: Method '{s}' in type '{s}' is marked with 'implement', but is not declared in any contract implemented by '{s}'.", .{ m.name, c_name_str, c_name_str });
                return error.TypeError;
            }
        } else if (c.platform_targets.len > 0 and !m.from_skill) {
            const kind_str = if (@hasField(@TypeOf(c.*), "methods")) "type" else "object";
            self.reportError(method.line, method.column, "TypeError: Method '{s}' in platform-specialized {s} '{s}' must implement a contract method.", .{ m.name, kind_str, c_name_str });
            return error.TypeError;
        }
    }
}

pub fn inferContractDecl(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    var cd = &node.data.contract_decl;
    if (cd.resolved_c_name == null) {
        if (self.module_prefix) |prefix| {
            cd.resolved_c_name = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ prefix, cd.name });
            try self.alias_map.put(cd.name, cd.resolved_c_name.?);
        } else {
            cd.resolved_c_name = cd.name;
        }
    }
    const actual_c_name = cd.resolved_c_name.?;
    const contract_type = try self.allocator.create(EiwaType);
    contract_type.* = .{ .Custom = actual_c_name };
    try scope.define(cd.name, contract_type, false, false);
    if (!std.mem.eql(u8, cd.name, actual_c_name)) {
        try scope.define(actual_c_name, contract_type, false, false);
    }
    try self.contracts_ast.put(actual_c_name, node);

    if (cd.generic_params.len > 0) {
        t.* = .Void;
        return;
    }

    // Register method signatures only (contracts have no bodies to check).
    for (cd.methods) |method| {
        if (method.data != .fun_decl) continue;
        const m = &method.data.fun_decl;
        var param_types = ArrayList(*const EiwaType).init(self.allocator);
        for (m.params) |p| {
            const p_t = if (p.type_ref) |tr| try self.resolveTypeRef(tr) else try self.resolveTypeName("Void", false);
            try param_types.append(p_t);
        }
        const ret_t = if (m.type_ref) |tr| try self.resolveTypeRef(tr) else try self.resolveTypeName("Void", false);
        m.resolved_c_name = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ actual_c_name, m.name });
        const fn_type = try self.allocator.create(EiwaType);
        fn_type.* = .{ .Function = .{
            .params = try param_types.toOwnedSlice(),
            .return_type = ret_t,
            .c_name = m.resolved_c_name.?,
            .receiver = contract_type,
        } };
        method.resolved_type = fn_type;
    }
    t.* = .Void;
}

pub fn inferSkillDecl(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    _ = scope;
    var sd = &node.data.skill_decl;
    if (sd.resolved_c_name == null) {
        if (self.module_prefix) |prefix| {
            sd.resolved_c_name = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ prefix, sd.name });
            try self.alias_map.put(sd.name, sd.resolved_c_name.?);
        } else {
            sd.resolved_c_name = sd.name;
        }
    }
    try self.skills_ast.put(sd.resolved_c_name.?, node);
    // Skill bodies are type-checked at the composition site (per consuming type),
    // never standalone.
    t.* = .Void;
}

pub fn inferFunDecl(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    var f = &node.data.fun_decl;
    for (f.annotations) |ann| {
        if (!std.mem.eql(u8, ann.name, "Embed")) continue;
        // v1: free functions only (no receiver, no enclosing type/object).
        if (f.receiver_type != null or scope.lookupVariable("this") != null or self.current_class_name != null) {
            self.reportError(node.line, node.column, "TypeError: '@Embed' is only supported on free functions.", .{});
            return error.TypeError;
        }

        try infer_call_mod.checkEmbedBlockUses(self, f.params, f.body);
        // Loop-driver shape once per definition (the inliner reads the flag).
        var shape_names = ArrayList([]const u8).init(self.allocator);
        defer shape_names.deinit();
        for (f.params) |pm| {
            const tr = pm.type_ref orelse continue;
            if (!tr.is_function) continue;
            try shape_names.append(pm.name);
        }
        f.is_loop_driver = infer_call_mod.funBodyLoopsAroundBlocks(f.body, shape_names.items);
    }
    if (f.generic_params.len > 0) {
        var my_list = self.generic_functions_ast.getPtr(f.name);
        if (my_list == null) {
            var new_list = ArrayList(*ASTNode).init(self.allocator);
            try new_list.append(node);
            try self.generic_functions_ast.put(f.name, new_list);
        } else {
            try my_list.?.append(node);
        }
        if (f.receiver_type != null) {
            if (self.extension_functions.getPtr(f.name)) |list| {
                var already_present = false;
                for (list.items) |existing| {
                    if (existing == node) {
                        already_present = true;
                        break;
                    }
                }
                if (!already_present) try list.append(node);
            } else {
                var list = ArrayList(*ASTNode).init(self.allocator);
                try list.append(node);
                try self.extension_functions.put(f.name, list);
            }
        }
        t.* = .Void;
        return;
    }
    // Parameter annotations were retired with `@Leaveable` (Phase 94):
    // any `@X` on a parameter is rejected.
    for (f.params) |p| {
        for (p.annotations) |ann| {
            self.reportError(node.line, node.column, "TypeError: Unknown parameter annotation '@{s}' on '{s}'.", .{ ann.name, p.name });
            return error.TypeError;
        }
    }
    // `@LoopDriver` is retired (P2): value delivery keys off `@Embed`
    // alone. The annotation stays inert for backward compatibility.
    var param_types = ArrayList(*const EiwaType).init(self.allocator);
    var mangled_name = ArrayList(u8).init(self.allocator);
    var receiver_type: ?*const EiwaType = null;
    if (f.receiver_type) |rt_ref| {
        receiver_type = self.resolveTypeRef(rt_ref) catch null;
    }

    const is_method = scope.lookupVariable("this") != null or receiver_type != null;
    const old_fn_type_c_name = self.current_type_c_name;
    if (receiver_type) |rec_t| {
        const base_t = core.extractBaseType(rec_t);
        const rec_name = switch (base_t.*) {
            .Custom => |n| self.alias_map.get(n) orelse n,
            .String => "core_String",
            .Int => "core_Int",
            .Double => "core_Double",
            .Bool => "core_Bool",
            .GenericInstance => |gi| gi.base_name,
            else => "type",
        };
        self.current_type_c_name = rec_name;
        try mangled_name.writer().print("{s}_{s}", .{ rec_name, f.name });
    } else if (scope.lookupVariable("this") != null) {
        const this_t = scope.lookupVariable("this").?;
        const base_t = core.extractBaseType(this_t);
        const class_name = if (self.current_class_name) |cname| (self.alias_map.get(cname) orelse cname) else (if (base_t.* == .Custom) base_t.Custom else (if (base_t.* == .Pointer and base_t.Pointer.* == .Custom) base_t.Pointer.Custom else (if (base_t.* == .Int) "core_Int" else (if (base_t.* == .Bool) "core_Bool" else (if (base_t.* == .String) "core_String" else f.name)))));

        self.current_type_c_name = class_name;
        try mangled_name.writer().print("{s}_{s}", .{ class_name, f.name });
    } else if (self.current_class_name) |class_name| {
        const actual_class = self.alias_map.get(class_name) orelse class_name;
        self.current_type_c_name = actual_class;
        try mangled_name.writer().print("{s}_{s}", .{ actual_class, f.name });
    } else if (self.module_prefix) |prefix| {
        try mangled_name.writer().print("{s}_{s}", .{ prefix, f.name });
    } else {
        try mangled_name.appendSlice(f.name);
    }
    defer self.current_type_c_name = old_fn_type_c_name;

    var is_overloaded = false;
    if (is_method or self.current_class_name != null) {
        if (self.current_class_methods) |methods| {
            var method_count: usize = 0;
            for (methods) |m| {
                if (m.data == .fun_decl and std.mem.eql(u8, m.data.fun_decl.name, f.name)) {
                    method_count += 1;
                }
            }
            if (method_count > 1) is_overloaded = true;
        }
    }

    var fun_scope = Scope.init(self.allocator, scope);
    fun_scope.is_function_boundary = true;
    defer fun_scope.deinit();

    if (receiver_type) |rec_t| {
        try fun_scope.define("this", rec_t, false, false);
    }

    for (f.params) |*p| {
        var param_type: *EiwaType = undefined;
        if (p.type_ref) |tr| {
            param_type = self.resolveTypeRef(tr) catch blk: {
                const gen_t = try self.allocator.create(EiwaType);
                gen_t.* = .{ .GenericParam = tr.name };
                break :blk gen_t;
            };

            // Varargs (`T...`): the body sees a `List<T>`.
            if (p.is_varargs) {
                param_type = try self.makeListType(param_type, node.line, node.column);
            }

            // Extensions always carry the param suffix: same-receiver/same-name
            // extensions with distinct signatures must not share a symbol.
            if (!is_method or is_overloaded or receiver_type != null) {
                try mangled_name.appendSlice("_");
                try param_type.formatSafe(mangled_name.writer());
            }
        } else {
            param_type = try self.allocator.create(EiwaType);
            param_type.* = .Void;
            if (!is_method or is_overloaded or receiver_type != null) {
                try mangled_name.appendSlice("_Void");
            }
        }

        try fun_scope.define(p.name, param_type, false, false);
        try param_types.append(param_type);

        if (p.initializer) |init_node| {
            if (self.pass == .validation) {
                const cloned_init = try self.cloneNode(init_node);
                cloned_init.expected_type = param_type;
                const init_type = try self.inferNode(cloned_init, &fun_scope);
                if (!self.isCompatible(param_type, init_type)) {
                    self.reportError(node.line, node.column, "TypeError: Default value type {f} is incompatible with parameter type {f}.", .{ init_type.*, param_type.* });
                    return error.TypeError;
                }
            }
        }
    }

    if (f.resolved_c_name != null) {
        // Already set (e.g. by monomorphizeFunction) — just ensure it's in functions_ast
        try self.functions_ast.put(f.resolved_c_name.?, node);
    } else if (std.mem.eql(u8, f.name, "main")) {
        f.resolved_c_name = "main";
        try self.functions_ast.put(f.resolved_c_name.?, node);
    } else {
        f.resolved_c_name = try mangled_name.toOwnedSlice();
        try self.functions_ast.put(f.resolved_c_name.?, node);
        if (!is_method and self.current_class_name == null) {
            try self.local_symbols.put(f.name, {});
            if (self.module_prefix != null) {
                try self.alias_map.put(f.name, f.resolved_c_name.?);
            }
        }
    }

    if (receiver_type != null) {
        if (self.extension_functions.getPtr(f.name)) |list| {
            var already_present = false;
            for (list.items) |existing| {
                if (existing == node) {
                    already_present = true;
                    break;
                }
            }
            if (!already_present) try list.append(node);
        } else {
            var list = ArrayList(*ASTNode).init(self.allocator);
            try list.append(node);
            try self.extension_functions.put(f.name, list);
        }
    }

    var return_type: *const EiwaType = undefined;
    var body_inferred = false;

    if (f.type_ref) |tr| {
        return_type = self.resolveTypeRef(tr) catch blk: {
            const gen_t = try self.allocator.create(EiwaType);
            gen_t.* = .{ .GenericParam = tr.name };
            break :blk gen_t;
        };
    } else if (f.is_expr_body) {
        if (self.pass != .declaration) {
            _ = try self.inferNode(f.body, &fun_scope);
            body_inferred = true;
            return_type = f.body.resolved_type.?;
        } else {
            const unk_t = try self.allocator.create(EiwaType);
            unk_t.* = .Unknown;
            return_type = unk_t;
        }
    } else {
        const void_t = try self.allocator.create(EiwaType);
        void_t.* = .Void;
        return_type = void_t;
    }

    const fn_type = try self.allocator.create(EiwaType);
    fn_type.* = .{ .Function = .{
        .params = try param_types.toOwnedSlice(),
        .return_type = return_type,
        .c_name = f.resolved_c_name.?,
        .receiver = if (receiver_type) |rec_t| rec_t else (if (scope.lookupVariable("this")) |this_t| this_t else null),
    } };

    const old_fn_return = self.current_fn_return;
    self.current_fn_return = return_type;
    defer self.current_fn_return = old_fn_return;

    if (node.resolved_type) |rt| {
        @constCast(rt).* = fn_type.*;
    } else {
        node.resolved_type = fn_type;
    }
    try scope.define(f.name, fn_type, false, true);

    if (self.pass == .declaration) {
        t.* = fn_type.*;
        return;
    }

    if (!body_inferred) {
        if (f.is_expr_body) {
            f.body.expected_type = return_type;
        }
        _ = try self.inferNode(f.body, &fun_scope);
    }

    if (f.is_expr_body) {
        if (!self.isCompatible(return_type, f.body.resolved_type.?)) {
            self.reportError(node.line, node.column, "TypeError: Expected {f} but found {f} in expression body.", .{ return_type.*, f.body.resolved_type.?.* });
            return error.TypeError;
        }
    } else if (return_type.* != .Void) {
        // Block bodies require explicit `return` on every path; otherwise the
        // backend emits a zero/null placeholder that surfaces as a
        // NullPointerException (or a silent wrong value) far from the bug.
        // Unknown/GenericParam declarations stay lenient via isCompatible.
        if (!infer_stmt_mod.bodyGuaranteesReturn(f.body)) {
            self.reportError(node.line, node.column, "TypeError: Missing return in function '{s}' with return type {f}. All code paths must return a value.", .{ f.name, return_type.* });
            return error.TypeError;
        }
    }
    t.* = fn_type.*;
}

pub fn inferVarDecl(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    const v = &node.data.var_decl;
    // Locals must keep their plain name: `{Obj}_{name}` would collide with a same-named method symbol.
    var in_function = false;
    var cur: ?*Scope = scope;
    while (cur) |s| {
        if (s.is_function_boundary or s.is_lambda_boundary) {
            in_function = true;
            break;
        }
        cur = s.parent;
    }
    if (self.current_class_name) |class_name| {
        if (!in_function) {
            const actual_class = self.alias_map.get(class_name) orelse class_name;
            @constCast(v).resolved_c_name = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ actual_class, v.name });
        }
    }
    var declared: ?*const EiwaType = null;
    if (v.type_ref) |tr| {
        declared = try self.resolveTypeRef(tr);
    }

    var inferred: ?*const EiwaType = null;
    if (v.initializer) |init_node| {
        if (declared) |d| {
            init_node.expected_type = d;
            init_node.resolved_type = null;
        }
        infer_stmt_mod.markTrailingValue(init_node, true);
        inferred = try self.inferNode(init_node, scope);
    }

    if (declared != null and inferred != null) {
        if (!self.isCompatible(declared.?, inferred.?)) {
            self.reportError(node.line, node.column, "TypeError: Expected {f} but found {f} for variable '{s}'.", .{ declared.?.*, inferred.?.*, v.name });
            return error.TypeError;
        }
    }

    const final_type = declared orelse (inferred orelse blk: {
        const void_t = try self.allocator.create(EiwaType);
        void_t.* = .Void;
        break :blk void_t;
    });
    try scope.define(v.name, final_type, v.is_mut, false);
    if (scope.symbols.getPtr(v.name)) |sym_ptr| {
        var sym = sym_ptr.*;
        if (sym.variable) |v_sym| {
            var new_v = v_sym;
            new_v.decl_node = node;
            // Preserve the boxed flag on re-inference (e.g. when the coroutines
            // transform re-validates a function body, `var x` was already marked
            // boxed by capture detection; `scope.define` above resets the
            // Variable struct, so restore it here).
            new_v.is_boxed = v.is_boxed;
            sym.variable = new_v;
            sym_ptr.* = sym;
        }
    }
    node.resolved_type = final_type;
    t.* = .Void;
}

fn hasAnnotation(annotations: []const ast.Annotation, name: []const u8) bool {
    for (annotations) |ann| {
        if (std.mem.eql(u8, ann.name, name)) return true;
    }
    return false;
}

pub fn inferLibDecl(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    const l = node.data.lib_decl;
    if (!self.matchesTarget(l.platform_targets)) {
        t.* = .Void;
        return;
    }
    const lib_type = try self.allocator.create(EiwaType);
    lib_type.* = .{ .Custom = l.name };
    try scope.define(l.name, lib_type, false, false);
    try self.local_symbols.put(l.name, {});
    try self.lib_symbols.put(l.name, {});
    try self.libs_ast.put(l.name, node);
    if (self.module_prefix) |prefix| {
        const aliased_lib = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ prefix, l.name });
        try self.libs_ast.put(aliased_lib, node);
    }

    for (l.functions) |func| {
        const f = &func.data.fun_decl;
        const full_name = try std.fmt.allocPrint(self.allocator, "{s}.{s}", .{ l.name, f.name });

        var ret_type: *EiwaType = undefined;
        if (f.type_ref) |tr| {
            ret_type = try self.resolveTypeRef(tr);
        } else {
            ret_type = try self.allocator.create(EiwaType);
            ret_type.* = .Void;
        }
        var c_name = f.name;
        for (f.annotations) |ann| {
            if (std.mem.eql(u8, ann.name, "Alias")) {
                if (ann.arguments.len > 0) {
                    c_name = ann.arguments[0];
                }
            }
        }
        var param_types = ArrayList(*const EiwaType).init(self.allocator);
        for (f.params) |p| {
            // A varargs parameter (`T...`) maps to the C `...` tail: it is NOT a
            // fixed parameter of the function signature (Phase 66).
            if (p.is_varargs) {
                if (p.annotations.len > 0) {
                    self.reportError(func.line, func.column, "TypeError: Annotations are not allowed on varargs parameter '{s}' of '{s}.{s}'.", .{ p.name, l.name, f.name });
                    return error.TypeError;
                }
                continue;
            }
            const p_t = if (p.type_ref) |tr| try self.resolveTypeRef(tr) else blk: {
                const v = try self.allocator.create(EiwaType);
                v.* = .Void;
                break :blk v;
            };
            for (p.annotations) |ann| {
                if (!std.mem.eql(u8, ann.name, "Int32")) {
                    self.reportError(func.line, func.column, "TypeError: Unknown parameter annotation '@{s}' on '{s}.{s}'.", .{ ann.name, l.name, f.name });
                    return error.TypeError;
                }
                if (p_t.* != .Int) {
                    self.reportError(func.line, func.column, "TypeError: '@Int32' on parameter '{s}' of '{s}.{s}' requires type Int.", .{ p.name, l.name, f.name });
                    return error.TypeError;
                }
            }
            try param_types.append(p_t);
        }
        const fn_type = try self.allocator.create(EiwaType);
        fn_type.* = .{ .Function = .{
            .params = try param_types.toOwnedSlice(),
            .return_type = ret_type,
            .c_name = c_name,
            .receiver = null,
        } };
        try scope.define(full_name, fn_type, false, true);
        try self.alias_map.put(full_name, c_name);
        try self.local_symbols.put(full_name, {});
    }
    t.* = .Void;
}

pub fn inferObjectDecl(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    var o = &node.data.object_decl;
    if (!self.matchesTarget(o.platform_targets)) {
        t.* = .Void;
        return;
    }
    const name = o.name orelse {
        self.reportError(node.line, node.column, "TypeError: Companion object must have a resolved bound name.", .{});
        return error.TypeError;
    };

    if (o.resolved_c_name == null) {
        if (self.module_prefix) |prefix| {
            o.resolved_c_name = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ prefix, name });
            try self.alias_map.put(name, o.resolved_c_name.?);
        } else {
            o.resolved_c_name = name;
        }
    }
    const actual_c_name = o.resolved_c_name.?;
    const obj_type = try self.allocator.create(EiwaType);
    obj_type.* = .{ .Custom = actual_c_name };
    if (scope.lookupVariable(name) == null) {
        _ = scope.define(name, obj_type, false, false) catch {};
    }
    if (!std.mem.eql(u8, name, actual_c_name)) {
        if (scope.lookupVariable(actual_c_name) == null) {
            _ = scope.define(actual_c_name, obj_type, false, false) catch {};
        }
    }

    try self.objects_ast.put(actual_c_name, node);

    {
        var has_annot = false;
        for (o.contracts) |cs| {
            if (std.mem.eql(u8, cs, "Annotable")) {
                has_annot = true;
                break;
            }
        }
        if (!has_annot) {
            var nc = try self.allocator.alloc([]const u8, o.contracts.len + 1);
            for (o.contracts, 0..) |item, i| {
                nc[i] = item;
            }
            nc[o.contracts.len] = "Annotable";
            o.contracts = nc;
        }
    }
    try generateAnnotMethods(self, node, o);

    try composeSkills(self, node, o);
    try validateContracts(self, node, o);

    // Set static block context
    const old_class_name = self.current_class_name;
    const old_class_methods = self.current_class_methods;
    self.current_class_name = name;
    self.current_class_methods = o.members;
    defer {
        self.current_class_name = old_class_name;
        self.current_class_methods = old_class_methods;
    }

    var obj_scope = Scope.init(self.allocator, scope);
    defer obj_scope.deinit();

    for (o.members) |member| {
        _ = try self.inferNode(member, &obj_scope);
    }
    if (o.init_blocks.len > 1) {
        const dup = o.init_blocks[1];
        self.reportError(dup.line, dup.column, "TypeError: Only one init {{}} block is allowed per object.", .{});
        return error.TypeError;
    }
    for (o.init_blocks) |init_node| {
        if (init_node.data != .init_decl) continue;
        if (try hasReturnStmt(init_node)) {
            self.reportError(init_node.line, init_node.column, "TypeError: 'return' is not allowed in object init {{}}.", .{});
            return error.TypeError;
        }
        // Init locals are body locals, not fields: no `{Obj}_{name}` mangling.
        var init_scope = Scope.init(self.allocator, &obj_scope);
        defer init_scope.deinit();
        init_scope.is_function_boundary = true;
        const ib = init_node.data.init_decl.body;
        if (ib.data == .block) {
            for (ib.data.block.statements) |s| {
                _ = try self.inferNode(s, &init_scope);
            }
        } else {
            _ = try self.inferNode(ib, &init_scope);
        }
    }
    t.* = .Void;
}

pub fn inferEnumDecl(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    var ed = &node.data.enum_decl;
    if (ed.resolved_c_name == null) {
        if (self.module_prefix) |prefix| {
            ed.resolved_c_name = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ prefix, ed.name });
            try self.alias_map.put(ed.name, ed.resolved_c_name.?);
        } else {
            ed.resolved_c_name = ed.name;
        }
    }
    const actual_c_name = ed.resolved_c_name.?;
    const enum_type = try self.allocator.create(EiwaType);
    enum_type.* = .{ .Custom = actual_c_name };

    if (scope.lookupVariable(ed.name) == null) {
        _ = scope.define(ed.name, enum_type, false, false) catch {};
    }
    if (!std.mem.eql(u8, ed.name, actual_c_name)) {
        if (scope.lookupVariable(actual_c_name) == null) {
            _ = scope.define(actual_c_name, enum_type, false, false) catch {};
        }
    }

    try self.enums_ast.put(actual_c_name, node);

    // Variant names must be unique in every enum.
    var variant_names = std.StringHashMap(void).init(self.allocator);
    defer variant_names.deinit();
    for (ed.variants) |variant| {
        if (variant_names.contains(variant.name)) {
            const err_line = if (variant.line > 0) variant.line else node.line;
            const err_col = if (variant.column > 0) variant.column else node.column;
            self.reportError(err_line, err_col, "TypeError: Duplicate enum variant '{s}' in enum '{s}'.", .{ variant.name, ed.name });
            return error.TypeError;
        }
        try variant_names.put(variant.name, {});
    }

    if (ed.value_type) |vt_ref| {
        const value_type = try validateEnumValueType(self, node, ed.name, vt_ref);
        var lit_arena = std.heap.ArenaAllocator.init(self.allocator);
        defer lit_arena.deinit();
        var scalar_lits = std.StringHashMap(void).init(lit_arena.allocator());
        defer scalar_lits.deinit();
        const scalar_kind = type_system.enumScalarKind(value_type.*);

        for (ed.variants) |variant| {
            const err_line = if (variant.line > 0) variant.line else node.line;
            const err_col = if (variant.column > 0) variant.column else node.column;
            const val_node = variant.value orelse {
                self.reportError(err_line, err_col, "TypeError: Enum variant '{s}' requires a value of type {f}.", .{ variant.name, value_type.* });
                return error.TypeError;
            };

            try checkEnumInitRefs(self, val_node, ed.name, false);
            val_node.expected_type = value_type;
            val_node.resolved_type = null;
            const actual = try self.inferNode(val_node, scope);
            if (!self.isCompatible(value_type, actual)) {
                self.reportError(val_node.line, val_node.column, "TypeError: Enum variant '{s}' expects {f} but found {f}.", .{ variant.name, value_type.*, actual.* });
                return error.TypeError;
            }
            try checkEnumInitRefs(self, val_node, ed.name, true);

            if (scalar_kind) |sk| {
                if (try extractEnumLiteralKey(val_node, sk, lit_arena.allocator())) |key| {
                    if (scalar_lits.contains(key)) {
                        self.reportError(val_node.line, val_node.column, "TypeError: Duplicate value for enum variant '{s}' in enum '{s}'.", .{ variant.name, ed.name });
                        return error.TypeError;
                    }
                    try scalar_lits.put(key, {});
                }
            }
        }
    } else {
        // Untyped enums keep the original no-value form.
        for (ed.variants) |variant| {
            if (variant.value) |val_node| {
                self.reportError(val_node.line, val_node.column, "TypeError: Enum '{s}' has no value type; declare 'enum {s}: T' to assign values.", .{ ed.name, ed.name });
                return error.TypeError;
            }
        }
    }

    t.* = .Void;
}

fn validateEnumValueType(self: *TypeChecker, node: *ASTNode, enum_name: []const u8, vt_ref: *const ast.ASTTypeRef) anyerror!*const EiwaType {
    if (vt_ref.is_nullable) {
        self.reportError(node.line, node.column, "TypeError: Enum '{s}' value type cannot be nullable.", .{enum_name});
        return error.TypeError;
    }
    if (vt_ref.is_function or vt_ref.is_array or vt_ref.union_types.len > 0 or vt_ref.generic_args.len > 0) {
        self.reportError(node.line, node.column, "TypeError: Unsupported value type for enum '{s}': use a scalar, concrete type or contract.", .{enum_name});
        return error.TypeError;
    }
    const resolved = try self.resolveTypeRef(vt_ref);
    switch (resolved.*) {
        .Int, .Double, .Bool, .String => return resolved,
        .Custom => |name| {
            if (type_system.enumScalarKind(resolved.*) != null) return resolved;
            const actual = self.alias_map.get(name) orelse name;
            if (self.enums_ast.contains(actual)) {
                self.reportError(node.line, node.column, "TypeError: Enum '{s}' value type cannot be another enum ('{s}').", .{ enum_name, vt_ref.name });
                return error.TypeError;
            }
            if (self.contracts_ast.contains(actual)) return resolved;
            if (self.classes_ast.get(actual)) |cn| {
                if (cn.data == .type_decl) return resolved;
            }
            self.reportError(node.line, node.column, "TypeError: Unknown or unsupported value type '{s}' for enum '{s}'.", .{ vt_ref.name, enum_name });
            return error.TypeError;
        },
        .GenericInstance => {
            self.reportError(node.line, node.column, "TypeError: Generic value types are not supported for enum '{s}'.", .{enum_name});
            return error.TypeError;
        },
        .Union => {
            self.reportError(node.line, node.column, "TypeError: Union or nullable value types are not supported for enum '{s}'.", .{enum_name});
            return error.TypeError;
        },
        else => {
            self.reportError(node.line, node.column, "TypeError: Unsupported value type for enum '{s}': use a scalar, concrete type or contract.", .{enum_name});
            return error.TypeError;
        },
    }
}

fn checkEnumInitRefs(self: *TypeChecker, expr: *ASTNode, enum_name: []const u8, check_resolved: bool) anyerror!void {
    switch (expr.data) {
        .unary_expr => |u| try checkEnumInitRefs(self, u.operand, enum_name, check_resolved),
        .binary_expr => |b| {
            try checkEnumInitRefs(self, b.left, enum_name, check_resolved);
            try checkEnumInitRefs(self, b.right, enum_name, check_resolved);
        },
        .call_expr => |c| {
            if (!enumInitCalleeIsConstructor(self, c.callee)) {
                self.reportError(expr.line, expr.column, "TypeError: Enum '{s}' value initializer only supports literals and constructor calls in v1.", .{enum_name});
                return error.TypeError;
            }
            for (c.arguments) |arg| try checkEnumInitRefs(self, arg, enum_name, check_resolved);
        },
        .identifier => |i| {
            if (check_resolved and i.resolved_c_name == null) {
                self.reportError(expr.line, expr.column, "TypeError: Enum '{s}' value initializer cannot reference variable or global state '{s}'.", .{ enum_name, i.name });
                return error.TypeError;
            }
        },
        .named_arg => |na| try checkEnumInitRefs(self, na.value, enum_name, check_resolved),
        .get_expr => |g| {
            if (g.object.data == .identifier) {
                const id = g.object.data.identifier;
                const actual = self.alias_map.get(id.name) orelse id.name;
                if (self.objects_ast.contains(actual)) {
                    self.reportError(expr.line, expr.column, "TypeError: Enum '{s}' value initializer cannot reference object/global member '{s}.{s}'.", .{ enum_name, id.name, g.name });
                    return error.TypeError;
                }
                if (self.enums_ast.contains(actual)) {
                    self.reportError(expr.line, expr.column, "TypeError: Enum '{s}' value initializer cannot reference enum '{s}'.", .{ enum_name, id.name });
                    return error.TypeError;
                }
            }
            if (check_resolved and std.mem.eql(u8, g.name, "value")) {
                if (g.object.resolved_type) |ort| {
                    const base = type_system.extractBaseType(ort).*;
                    if (base == .Custom) {
                        const actual = self.alias_map.get(base.Custom) orelse base.Custom;
                        if (self.enums_ast.contains(actual)) {
                            self.reportError(expr.line, expr.column, "TypeError: Enum '{s}' value initializer cannot reference the value of enum '{s}'.", .{ enum_name, actual });
                            return error.TypeError;
                        }
                    }
                }
            }
            try checkEnumInitRefs(self, g.object, enum_name, check_resolved);
        },
        .set_expr => |s| {
            try checkEnumInitRefs(self, s.object, enum_name, check_resolved);
            try checkEnumInitRefs(self, s.value, enum_name, check_resolved);
        },
        .index_expr => |i| {
            try checkEnumInitRefs(self, i.object, enum_name, check_resolved);
            try checkEnumInitRefs(self, i.index, enum_name, check_resolved);
        },
        .index_set_expr => |i| {
            try checkEnumInitRefs(self, i.object, enum_name, check_resolved);
            try checkEnumInitRefs(self, i.index, enum_name, check_resolved);
            try checkEnumInitRefs(self, i.value, enum_name, check_resolved);
        },
        .ternary_expr => |t| {
            try checkEnumInitRefs(self, t.condition, enum_name, check_resolved);
            try checkEnumInitRefs(self, t.then_branch, enum_name, check_resolved);
            if (t.else_branch) |e| try checkEnumInitRefs(self, e, enum_name, check_resolved);
        },
        .as_expr => |a| try checkEnumInitRefs(self, a.value, enum_name, check_resolved),
        .is_expr => |i| try checkEnumInitRefs(self, i.value, enum_name, check_resolved),
        .string_template => |st| {
            for (st.parts) |part| try checkEnumInitRefs(self, part, enum_name, check_resolved);
        },
        .array_literal => |a| {
            for (a.elements) |elem| try checkEnumInitRefs(self, elem, enum_name, check_resolved);
        },
        .map_literal => |m| {
            for (m.elements) |elem| try checkEnumInitRefs(self, elem, enum_name, check_resolved);
        },
        .if_expr => |i| {
            try checkEnumInitRefs(self, i.condition, enum_name, check_resolved);
            try checkEnumInitRefs(self, i.then_branch, enum_name, check_resolved);
            if (i.else_branch) |e| try checkEnumInitRefs(self, e, enum_name, check_resolved);
        },
        .when_expr => |w| {
            if (w.subject) |s| try checkEnumInitRefs(self, s, enum_name, check_resolved);
            for (w.cases) |c| {
                for (c.conds) |cond| try checkEnumInitRefs(self, cond, enum_name, check_resolved);
                try checkEnumInitRefs(self, c.body, enum_name, check_resolved);
            }
        },
        .block => |b| {
            for (b.statements) |s| try checkEnumInitRefs(self, s, enum_name, check_resolved);
        },
        .try_stmt => |t| {
            try checkEnumInitRefs(self, t.body, enum_name, check_resolved);
            for (t.catches) |c| try checkEnumInitRefs(self, c.body, enum_name, check_resolved);
        },
        .lambda_expr => |l| {
            for (l.body) |s| try checkEnumInitRefs(self, s, enum_name, check_resolved);
        },
        else => {},
    }
}

fn enumInitCalleeIsConstructor(self: *TypeChecker, callee: *ASTNode) bool {
    if (callee.data != .identifier) return false;
    const id = callee.data.identifier;
    return enumInitIsCtorName(self, id.name) or
        (if (id.resolved_c_name) |rcn| enumInitIsCtorName(self, rcn) else false);
}

fn enumInitIsCtorName(self: *TypeChecker, name: []const u8) bool {
    const actual = self.alias_map.get(name) orelse name;
    if (self.classes_ast.get(actual)) |cn| {
        if (cn.data == .type_decl) return true;
    }
    return false;
}

fn extractEnumLiteralKey(expr: *ASTNode, kind: type_system.EnumScalarKind, alloc: std.mem.Allocator) !?[]const u8 {
    switch (kind) {
        .int => {
            switch (expr.data) {
                .int_literal => |v| return try std.fmt.allocPrint(alloc, "{d}", .{v}),
                .unary_expr => |u| {
                    if (u.operator == .minus and u.operand.data == .int_literal) {
                        return try std.fmt.allocPrint(alloc, "{d}", .{-u.operand.data.int_literal});
                    }
                    return null;
                },
                else => return null,
            }
        },
        .double => {
            var value: ?f64 = null;
            switch (expr.data) {
                .double_literal => |v| value = v,
                .int_literal => |v| value = @floatFromInt(v),
                .unary_expr => |u| {
                    if (u.operator != .minus) return null;
                    if (u.operand.data == .double_literal) value = -u.operand.data.double_literal
                    else if (u.operand.data == .int_literal) value = @floatFromInt(-u.operand.data.int_literal);
                },
                else => return null,
            }
            const dv = value orelse return null;
            const norm = if (dv == 0.0) 0.0 else dv;
            return try std.fmt.allocPrint(alloc, "{x}", .{@as(u64, @bitCast(norm))});
        },
        .bool => {
            return switch (expr.data) {
                .bool_literal => |v| if (v) "true" else "false",
                else => null,
            };
        },
        .string => {
            return switch (expr.data) {
                .string_literal => |s| try alloc.dupe(u8, s),
                else => null,
            };
        },
    }
}

pub fn inferUnionDecl(self: *TypeChecker, node: *ASTNode, scope: *Scope, t: *EiwaType) anyerror!void {
    var ud = &node.data.union_decl;
    if (ud.resolved_c_name == null) {
        if (self.module_prefix) |prefix| {
            ud.resolved_c_name = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ prefix, ud.name });
            try self.alias_map.put(ud.name, ud.resolved_c_name.?);
        } else {
            ud.resolved_c_name = ud.name;
        }
    }
    const actual_c_name = ud.resolved_c_name.?;
    const union_type = try self.allocator.create(EiwaType);
    union_type.* = .{ .Custom = actual_c_name };

    if (scope.lookupVariable(ud.name) == null) {
        _ = scope.define(ud.name, union_type, false, false) catch {};
    }
    if (!std.mem.eql(u8, ud.name, actual_c_name)) {
        if (scope.lookupVariable(actual_c_name) == null) {
            _ = scope.define(actual_c_name, union_type, false, false) catch {};
        }
    }

    try self.unions_ast.put(actual_c_name, node);

    if (ud.members.len == 0) {
        self.reportError(node.line, node.column, "TypeError: union '{s}' must declare at least one member.", .{ud.name});
        return error.TypeError;
    }
    var seen = std.StringHashMap(void).init(self.allocator);
    defer seen.deinit();
    var seen_wire = std.StringHashMap(void).init(self.allocator);
    defer seen_wire.deinit();
    for (ud.members) |m| {
        if (seen.contains(m.name)) {
            self.reportError(node.line, node.column, "TypeError: duplicate member '{s}' in union '{s}'.", .{ m.name, ud.name });
            return error.TypeError;
        }
        try seen.put(m.name, {});
        const wire = m.alias orelse lowerUnionWire(self, m.name);
        if (seen_wire.contains(wire)) {
            self.reportError(node.line, node.column, "TypeError: duplicate wire key '{s}' in union '{s}'.", .{ wire, ud.name });
            return error.TypeError;
        }
        try seen_wire.put(wire, {});
        const member_c = self.alias_map.get(m.name) orelse m.name;
        const member_node = self.classes_ast.get(member_c);
        if (member_node == null or member_node.?.data != .type_decl) {
            self.reportError(node.line, node.column, "TypeError: unknown member type '{s}' in union '{s}'. Members must be concrete types declared in this module.", .{ m.name, ud.name });
            return error.TypeError;
        }
        const mt = member_node.?.data.type_decl;
        if (mt.generic_params.len > 0) {
            self.reportError(node.line, node.column, "TypeError: generic member '{s}' is not supported in union '{s}' (v1).", .{ m.name, ud.name });
            return error.TypeError;
        }
        if (isUnionScalar(m.name)) {
            self.reportError(node.line, node.column, "TypeError: primitive '{s}' cannot be a union member in '{s}'. Use an open union type (A | B) instead.", .{ m.name, ud.name });
            return error.TypeError;
        }
        if (!mt.serde_generated) {
            self.reportError(node.line, node.column, "TypeError: member '{s}' must be declared before union '{s}' so its serializers exist.", .{ m.name, ud.name });
            return error.TypeError;
        }
        if (!self.implementsContract(m.name, "Serializable")) {
            self.reportError(node.line, node.column, "TypeError: member '{s}' of union '{s}' must implement Serializable.", .{ m.name, ud.name });
            return error.TypeError;
        }
    }
    if (!ud.serde_generated) {
        ud.serde_generated = true;
        try generateUnionSerialize(self, node, ud);
        try generateUnionDeserialize(self, node, ud);
        try generateUnionStringables(self, node, ud);
    }
    const actual_c_infer = ud.resolved_c_name.?;
    try inferUnionMethods(self, ud, scope, actual_c_infer);
    t.* = .Void;
}

fn inferUnionMethods(self: *TypeChecker, ud: anytype, scope: *Scope, actual_c_name: []const u8) anyerror!void {
    for (ud.methods) |method| {
        try inferUnionMethod(self, method, scope, actual_c_name);
    }
}

fn inferUnionMethod(self: *TypeChecker, method: *ASTNode, scope: *Scope, actual_c_name: []const u8) anyerror!void {
        var union_scope = Scope.init(self.allocator, scope);
        defer union_scope.deinit();
        const union_t = try self.allocator.create(EiwaType);
        union_t.* = .{ .Custom = actual_c_name };
        try union_scope.define("this", union_t, false, false);
        const old_class_name = self.current_class_name;
        const old_type_c_name = self.current_type_c_name;
        self.current_class_name = actual_c_name;
        self.current_type_c_name = actual_c_name;
        defer {
            self.current_class_name = old_class_name;
            self.current_type_c_name = old_type_c_name;
        }
        _ = try self.inferNode(method, &union_scope);
}

fn isUnionScalar(name: []const u8) bool {
    for ([_][]const u8{ "Int", "Double", "Bool", "String", "Pointer" }) |s| {
        if (std.mem.eql(u8, name, s)) return true;
    }
    return false;
}

/// Companion key for a structural union. Member order is significant.
fn unionAnonKey(self: *TypeChecker, typ: *const EiwaType) ![]const u8 {
    var buf = ArrayList(u8).init(self.allocator);
    defer buf.deinit();
    try typ.formatSafe(buf.writer());
    return try buf.toOwnedSlice();
}

/// Backing entry for an anonymous `A | B`, so downstream paths reuse the
/// declared machinery.
pub fn ensureAnonUnion(self: *TypeChecker, typ: *const EiwaType, line: usize, col: usize) anyerror!*ASTNode {
    const key = try unionAnonKey(self, typ);
    if (self.unions_ast.get(key)) |existing| return existing;
    const members = core.closedUnionOf(self, typ) orelse {
        self.reportError(line, col, "TypeError: not a closed union (members must be concrete types or String).", .{});
        return error.TypeError;
    };
    var converted = try self.allocator.alloc(ast.UnionMember, members.len);
    for (members, 0..) |m, i| {
        var wire_buf = ArrayList(u8).init(self.allocator);
        defer wire_buf.deinit();
        const short = EiwaType.shortName(m.canonical);
        const src = if (m.is_string) "String" else short;
        for (src) |c| try wire_buf.append(std.ascii.toLower(c));
        converted[i] = .{
            .name = m.canonical,
            .alias = try wire_buf.toOwnedSlice(),
            .is_string = m.is_string,
            .scalar = m.scalar,
        };
    }
    const unode = try self.allocator.create(ASTNode);
    unode.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .union_decl = .{
            .annotations = &.{},
            .name = key,
            .members = converted,
            .methods = &.{},
            .resolved_c_name = key,
            .serde_generated = false,
            .platform_targets = &.{},
        } },
    };
    try self.unions_ast.put(key, unode);
    try self.alias_map.put(key, key);
    return unode;
}

fn anonHasMethod(unode: *ASTNode, name: []const u8) bool {
    for (unode.data.union_decl.methods) |m| {
        if (m.data == .fun_decl and std.mem.eql(u8, m.data.fun_decl.name, name)) return true;
    }
    return false;
}

fn validateAnonMembers(self: *TypeChecker, use_node: *ASTNode, unode: *ASTNode, need_serialize: bool) anyerror!void {
    for (unode.data.union_decl.members) |m| {
        if (m.is_string or m.scalar != null) continue;
        const member_node = self.classes_ast.get(m.name);
        if (member_node == null or member_node.?.data != .type_decl) {
            self.reportError(use_node.line, use_node.column, "TypeError: unknown member type '{s}' in anonymous union.", .{m.name});
            return error.TypeError;
        }
        const mt = member_node.?.data.type_decl;
        if (need_serialize) {
            if (!mt.serde_generated) {
                self.reportError(use_node.line, use_node.column, "TypeError: member '{s}' must be declared before use so its serializers exist.", .{m.name});
                return error.TypeError;
            }
            if (!self.implementsContract(m.name, "Serializable")) {
                self.reportError(use_node.line, use_node.column, "TypeError: member '{s}' of anonymous union must implement Serializable.", .{m.name});
                return error.TypeError;
            }
        }
    }
}

fn inferAnonMethods(self: *TypeChecker, unode: *ASTNode, before: usize) anyerror!void {
    const ud = &unode.data.union_decl;
    var uscope = Scope.init(self.allocator, &self.global_scope);
    defer uscope.deinit();
    for (ud.methods[before..]) |method| {
        // Bodies stay hollow when first generated during the declaration
        // pass (fun bodies infer in a later pass). Skip fully inferred
        // methods so a later pass heals the rest without double-emitting.
        if (method.data.fun_decl.body.resolved_type != null) continue;
        try inferUnionMethod(self, method, &uscope, ud.resolved_c_name.?);
        var already = false;
        for (self.monomorphized_nodes.items) |m| {
            if (m == method) {
                already = true;
                break;
            }
        }
        if (!already) try self.monomorphized_nodes.append(method);
    }
}

pub fn ensureAnonSerialize(self: *TypeChecker, use_node: *ASTNode, typ: *const EiwaType) anyerror!*ASTNode {
    const unode = try ensureAnonUnion(self, typ, use_node.line, use_node.column);
    if (!anonHasMethod(unode, "serialize")) {
        try validateAnonMembers(self, use_node, unode, true);
        const ud = &unode.data.union_decl;
        const before = ud.methods.len;
        try generateUnionSerialize(self, use_node, ud);
        try inferAnonMethods(self, unode, before);
    } else if (self.pass != .declaration) {
        try inferAnonMethods(self, unode, 0);
    }
    return unode;
}

pub fn ensureAnonDeserialize(self: *TypeChecker, use_node: *ASTNode, typ: *const EiwaType) anyerror!*ASTNode {
    const unode = try ensureAnonUnion(self, typ, use_node.line, use_node.column);
    const ud = &unode.data.union_decl;
    const actual_c_name = ud.resolved_c_name.?;
    if (self.objects_ast.get(actual_c_name)) |existing_obj| {
        for (existing_obj.data.object_decl.members) |m| {
            if (m.data == .fun_decl and std.mem.eql(u8, m.data.fun_decl.name, "deserialize")) return unode;
        }
    }
    try validateAnonMembers(self, use_node, unode, true);
    try generateUnionDeserialize(self, use_node, ud);
    return unode;
}

pub fn ensureAnonStringables(self: *TypeChecker, use_node: *ASTNode, typ: *const EiwaType) anyerror!*ASTNode {
    const unode = try ensureAnonUnion(self, typ, use_node.line, use_node.column);
    if (!anonHasMethod(unode, "toString")) {
        try validateAnonMembers(self, use_node, unode, false);
        const ud = &unode.data.union_decl;
        const before = ud.methods.len;
        try generateUnionStringables(self, use_node, ud);
        try inferAnonMethods(self, unode, before);
    } else if (self.pass != .declaration) {
        try inferAnonMethods(self, unode, 0);
    }
    return unode;
}

fn unionWireKey(self: *TypeChecker, m: *const ast.UnionMember) []const u8 {
    return m.alias orelse lowerUnionWire(self, m.name);
}

fn unionExpectedKeys(self: *TypeChecker, ud: anytype) ![]const u8 {
    var buf = ArrayList(u8).init(self.allocator);
    for (ud.members, 0..) |m, i| {
        if (i > 0) try buf.appendSlice("|");
        try buf.appendSlice(unionWireKey(self, &m));
    }
    return try buf.toOwnedSlice();
}

fn makeUnionTypeRef(self: *TypeChecker, line: usize, col: usize, name: []const u8) !*const ast.ASTTypeRef {
    const tr = try self.allocator.create(ast.ASTTypeRef);
    tr.* = .{
        .name = name,
        .generic_args = &.{},
        .is_array = false,
        .is_nullable = false,
    };
    _ = line;
    _ = col;
    return tr;
}

fn makeUnionBlock(self: *TypeChecker, line: usize, col: usize, stmts: []const *ASTNode) !*ASTNode {
    const b = try self.allocator.create(ASTNode);
    b.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .block = .{ .statements = stmts } },
    };
    return b;
}

fn makeUnionReturn(self: *TypeChecker, line: usize, col: usize, value: *ASTNode) !*ASTNode {
    const r = try self.allocator.create(ASTNode);
    r.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .return_stmt = .{ .value = value } },
    };
    return r;
}

fn makeUnionThrowReturn(self: *TypeChecker, line: usize, col: usize, msg: []const u8) !*ASTNode {
    const msg_lit = try makeStringLiteral(self, line, col, msg);
    const exc_args = try self.allocator.alloc(*ASTNode, 1);
    exc_args[0] = msg_lit;
    const exc = try makeCall(self, line, col, "Exception", exc_args, &.{});
    const throw_node = try self.allocator.create(ASTNode);
    throw_node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .throw_stmt = .{ .expr = exc } },
    };
    return try makeUnionReturn(self, line, col, throw_node);
}

fn makeUnionIs(self: *TypeChecker, line: usize, col: usize, recv_name: []const u8, target: []const u8) !*ASTNode {
    const recv = try makeIdent(self, line, col, recv_name);
    const tr = try makeUnionTypeRef(self, line, col, target);
    const n = try self.allocator.create(ASTNode);
    n.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .is_expr = .{ .value = recv, .type_ref = tr, .is_not = false } },
    };
    return n;
}

fn makeUnionAs(self: *TypeChecker, line: usize, col: usize, recv_name: []const u8, target: []const u8) !*ASTNode {
    const recv = try makeIdent(self, line, col, recv_name);
    const tr = try makeUnionTypeRef(self, line, col, target);
    const n = try self.allocator.create(ASTNode);
    n.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .as_expr = .{ .value = recv, .type_ref = tr } },
    };
    return n;
}

fn makeUnionVar(self: *TypeChecker, line: usize, col: usize, name: []const u8, init: *ASTNode) !*ASTNode {
    const v = try self.allocator.create(ASTNode);
    v.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .var_decl = .{
            .is_mut = false,
            .name = name,
            .type_ref = null,
            .initializer = init,
            .is_boxed = false,
            .resolved_c_name = null,
        } },
    };
    return v;
}

fn makeUnionField(self: *TypeChecker, line: usize, col: usize, obj_name: []const u8, field: []const u8) !*ASTNode {
    const obj = try makeIdent(self, line, col, obj_name);
    const n = try self.allocator.create(ASTNode);
    n.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .get_expr = .{ .object = obj, .name = field, .is_safe = false } },
    };
    return n;
}

fn makeUnionIfReturn(self: *TypeChecker, line: usize, col: usize, cond: *ASTNode, ret_val: *ASTNode) !*ASTNode {
    const ret = try makeUnionReturn(self, line, col, ret_val);
    const stmts = try self.allocator.alloc(*ASTNode, 1);
    stmts[0] = ret;
    const body = try makeUnionBlock(self, line, col, stmts);
    const n = try self.allocator.create(ASTNode);
    n.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .if_expr = .{ .condition = cond, .then_branch = body, .else_branch = null, .is_value = false } },
    };
    return n;
}

fn generateUnionSerialize(self: *TypeChecker, node: *ASTNode, ud: anytype) anyerror!void {
    const line = node.line;
    const col = node.column;
    const actual_c_name = ud.resolved_c_name.?;

    var stmts = ArrayList(*ASTNode).init(self.allocator);
    defer stmts.deinit();
    for (ud.members) |m| {
        const cond = try makeUnionIs(self, line, col, "this", m.name);
        const casted = try makeUnionAs(self, line, col, "this", m.name);
        const ser_val = if (m.is_string or m.scalar != null) blk: {
            const box_args = try self.allocator.alloc(*ASTNode, 1);
            box_args[0] = casted;
            const box_fn: []const u8 = if (m.is_string) "SerdeString" else switch (m.scalar.?) {
                .Int => "SerdeInt",
                .Double => "SerdeDouble",
                .Bool => "SerdeBool",
            };
            break :blk try makeCall(self, line, col, box_fn, box_args, &.{});
        } else blk: {
            break :blk try makeObjMethodCall(self, line, col, casted, "serialize", &.{});
        };
        const key_lit = try makeStringLiteral(self, line, col, unionWireKey(self, &m));
        const field_args = try self.allocator.alloc(*ASTNode, 2);
        field_args[0] = key_lit;
        field_args[1] = ser_val;
        const field = try makeCall(self, line, col, "SerdeField", field_args, &.{});
        const arr_elems = try self.allocator.alloc(*ASTNode, 1);
        arr_elems[0] = field;
        const arr = try self.allocator.create(ASTNode);
        arr.* = .{
            .line = line,
            .column = col,
            .resolved_type = null,
            .expected_type = null,
            .data = .{ .array_literal = .{ .elements = arr_elems } },
        };
        const wrap_args = try self.allocator.alloc(*ASTNode, 1);
        wrap_args[0] = arr;
        const wrapped = try makeCall(self, line, col, "SerdeObject", wrap_args, &.{});
        try stmts.append(try makeUnionIfReturn(self, line, col, cond, wrapped));
    }
    const keys = try unionExpectedKeys(self, ud);
    const unreachable_msg = try std.fmt.allocPrint(self.allocator, "Unreachable union variant for '{s}'. Expected one of '{s}'", .{ ud.name, keys });
    try stmts.append(try makeUnionThrowReturn(self, line, col, unreachable_msg));

    const ret_tr = try makeUnionTypeRef(self, line, col, "SerdeValue");
    const body = try makeUnionBlock(self, line, col, try stmts.toOwnedSlice());
    const serialize_fn = try self.allocator.create(ASTNode);
    serialize_fn.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .fun_decl = .{
            .annotations = &.{},
            .modifiers = &[_]ast.TokenType{.kw_implement},
            .name = "serialize",
            .generic_params = &[_][]const u8{},
            .params = &.{},
            .type_ref = ret_tr,
            .body = body,
            .is_expr_body = false,
            .resolved_c_name = null,
        } },
    };

    // Pre-register `{Union}_serialize` like type methods so callers resolve.
    const m_c_name = try std.fmt.allocPrint(self.allocator, "{s}_serialize", .{actual_c_name});
    serialize_fn.data.fun_decl.resolved_c_name = m_c_name;
    try self.functions_ast.put(m_c_name, serialize_fn);
    const union_t = try self.allocator.create(EiwaType);
    union_t.* = .{ .Custom = actual_c_name };
    const ret_t = try self.resolveTypeName("SerdeValue", false);
    const fn_t = try self.allocator.create(EiwaType);
    fn_t.* = .{ .Function = .{
        .params = &.{},
        .return_type = ret_t,
        .c_name = m_c_name,
        .receiver = union_t,
    } };
    serialize_fn.resolved_type = fn_t;

    const new_methods = try self.allocator.alloc(*ASTNode, ud.methods.len + 1);
    for (ud.methods, 0..) |mm, i| new_methods[i] = mm;
    new_methods[ud.methods.len] = serialize_fn;
    ud.methods = new_methods;
}

fn generateUnionDeserialize(self: *TypeChecker, node: *ASTNode, ud: anytype) anyerror!void {
    const line = node.line;
    const col = node.column;
    const actual_c_name = ud.resolved_c_name.?;

    const val_tr = try makeUnionTypeRef(self, line, col, "SerdeValue");
    const params = try self.allocator.alloc(ast.Param, 1);
    params[0] = .{ .name = "value", .type_ref = val_tr, .initializer = null };
    const ret_tr = try makeUnionTypeRef(self, line, col, ud.name);

    var stmts = ArrayList(*ASTNode).init(self.allocator);
    defer stmts.deinit();

    const value_ident = try makeIdent(self, line, col, "value");
    const as_args = try self.allocator.alloc(*ASTNode, 1);
    as_args[0] = value_ident;
    const as_obj = try makeCall(self, line, col, "asSerdeObject", as_args, &.{});
    try stmts.append(try makeUnionVar(self, line, col, "obj", as_obj));
    const fields_get = try makeUnionField(self, line, col, "obj", "fields");
    const size_call = try makeObjMethodCall(self, line, col, fields_get, "size", &.{});
    const one_lit = try self.allocator.create(ASTNode);
    one_lit.* = .{ .line = line, .column = col, .resolved_type = null, .expected_type = null, .data = .{ .int_literal = 1 } };
    const ne_cond = try self.allocator.create(ASTNode);
    ne_cond.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .binary_expr = .{ .left = size_call, .op = .bang_eq, .right = one_lit } },
    };
    const keys = try unionExpectedKeys(self, ud);
    const card_msg = try std.fmt.allocPrint(self.allocator, "Expected exactly one variant of union '{s}' (one of '{s}')", .{ ud.name, keys });
    try stmts.append(try makeUnionIfReturn(self, line, col, ne_cond, (try makeUnionThrowNode(self, line, col, card_msg))));

    const fields_get2 = try makeUnionField(self, line, col, "obj", "fields");
    const zero_lit = try self.allocator.create(ASTNode);
    zero_lit.* = .{ .line = line, .column = col, .resolved_type = null, .expected_type = null, .data = .{ .int_literal = 0 } };
    const get_args = try self.allocator.alloc(*ASTNode, 1);
    get_args[0] = zero_lit;
    const first = try makeObjMethodCall(self, line, col, fields_get2, "get", get_args);
    const key_get = try self.allocator.create(ASTNode);
    key_get.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .get_expr = .{ .object = first, .name = "name", .is_safe = false } },
    };
    try stmts.append(try makeUnionVar(self, line, col, "key", key_get));

    const fields_get3 = try makeUnionField(self, line, col, "obj", "fields");
    const zero_lit2 = try self.allocator.create(ASTNode);
    zero_lit2.* = .{ .line = line, .column = col, .resolved_type = null, .expected_type = null, .data = .{ .int_literal = 0 } };
    const get_args2 = try self.allocator.alloc(*ASTNode, 1);
    get_args2[0] = zero_lit2;
    const first2 = try makeObjMethodCall(self, line, col, fields_get3, "get", get_args2);
    const val_get = try self.allocator.create(ASTNode);
    val_get.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .get_expr = .{ .object = first2, .name = "value", .is_safe = false } },
    };
    try stmts.append(try makeUnionVar(self, line, col, "inner", val_get));

    for (ud.members) |m| {
        const key_ident = try makeIdent(self, line, col, "key");
        const wire_lit = try makeStringLiteral(self, line, col, unionWireKey(self, &m));
        const eq_cond = try self.allocator.create(ASTNode);
        eq_cond.* = .{
            .line = line,
            .column = col,
            .resolved_type = null,
            .expected_type = null,
            .data = .{ .binary_expr = .{ .left = key_ident, .op = .eq_eq, .right = wire_lit } },
        };
        const member_ident = try makeIdent(self, line, col, m.name);
        const inner_ident = try makeIdent(self, line, col, "inner");
        const inner_args = try self.allocator.alloc(*ASTNode, 1);
        inner_args[0] = inner_ident;
        const member_des = if (m.is_string or m.scalar != null) blk: {
            const as_fn: []const u8 = if (m.is_string) "asString" else switch (m.scalar.?) {
                .Int => "asInt",
                .Double => "asDouble",
                .Bool => "asBool",
            };
            break :blk try makeCall(self, line, col, as_fn, inner_args, &.{});
        } else
            try makeObjMethodCall(self, line, col, member_ident, "deserialize", inner_args);
        try stmts.append(try makeUnionIfReturn(self, line, col, eq_cond, member_des));
    }

    const p1 = try makeStringLiteral(self, line, col, "Unknown variant '");
    const key_ident2 = try makeIdent(self, line, col, "key");
    const p3_text = try std.fmt.allocPrint(self.allocator, "' for union '{s}'. Expected one of '{s}'", .{ ud.name, keys });
    const p3 = try makeStringLiteral(self, line, col, p3_text);
    const cat1 = try self.allocator.create(ASTNode);
    cat1.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .binary_expr = .{ .left = p1, .op = .plus, .right = key_ident2 } },
    };
    const cat2 = try self.allocator.create(ASTNode);
    cat2.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .binary_expr = .{ .left = cat1, .op = .plus, .right = p3 } },
    };
    const exc_args = try self.allocator.alloc(*ASTNode, 1);
    exc_args[0] = cat2;
    const exc = try makeCall(self, line, col, "Exception", exc_args, &.{});
    const throw_node = try self.allocator.create(ASTNode);
    throw_node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .throw_stmt = .{ .expr = exc } },
    };
    try stmts.append(try makeUnionReturn(self, line, col, throw_node));

    const body = try makeUnionBlock(self, line, col, try stmts.toOwnedSlice());
    const des_c_name = try std.fmt.allocPrint(self.allocator, "{s}_deserialize", .{actual_c_name});
    const deserialize_fn = try self.allocator.create(ASTNode);
    deserialize_fn.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .fun_decl = .{
            .annotations = &.{},
            .modifiers = &.{},
            .name = "deserialize",
            .generic_params = &.{},
            .params = params,
            .type_ref = ret_tr,
            .body = body,
            .is_expr_body = false,
            .resolved_c_name = des_c_name,
        } },
    };
    try emitDeserializeCompanion(self, node, ud, actual_c_name, deserialize_fn);
}

fn registerUnionMethod(self: *TypeChecker, ud: anytype, actual_c_name: []const u8, fn_node: *ASTNode, ret_type_name: []const u8, params: []const *const EiwaType) anyerror!void {
    const m_c_name = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ actual_c_name, fn_node.data.fun_decl.name });
    fn_node.data.fun_decl.resolved_c_name = m_c_name;
    try self.functions_ast.put(m_c_name, fn_node);
    const union_t = try self.allocator.create(EiwaType);
    union_t.* = .{ .Custom = actual_c_name };
    const ret_t = try self.resolveTypeName(ret_type_name, false);
    const fn_t = try self.allocator.create(EiwaType);
    fn_t.* = .{ .Function = .{
        .params = params,
        .return_type = ret_t,
        .c_name = m_c_name,
        .receiver = union_t,
    } };
    fn_node.resolved_type = fn_t;
    const new_methods = try self.allocator.alloc(*ASTNode, ud.methods.len + 1);
    for (ud.methods, 0..) |mm, i| new_methods[i] = mm;
    new_methods[ud.methods.len] = fn_node;
    ud.methods = new_methods;
}

fn generateUnionStringables(self: *TypeChecker, node: *ASTNode, ud: anytype) anyerror!void {
    const line = node.line;
    const col = node.column;
    const actual_c_name = ud.resolved_c_name.?;

    const delegates = [_]struct { name: []const u8, ret: []const u8 }{
        .{ .name = "toString", .ret = "String" },
        .{ .name = "hashCode", .ret = "Int" },
    };
    for (delegates) |d| {
        var stmts = ArrayList(*ASTNode).init(self.allocator);
        defer stmts.deinit();
        for (ud.members) |m| {
            const cond = try makeUnionIs(self, line, col, "this", m.name);
            const casted = try makeUnionAs(self, line, col, "this", m.name);
            const call = try makeObjMethodCall(self, line, col, casted, d.name, &.{});
            try stmts.append(try makeUnionIfReturn(self, line, col, cond, call));
        }
        const msg = try std.fmt.allocPrint(self.allocator, "Unreachable union variant for '{s}'", .{ud.name});
        try stmts.append(try makeUnionThrowReturn(self, line, col, msg));
        const ret_tr = try makeUnionTypeRef(self, line, col, d.ret);
        const fn_node = try self.allocator.create(ASTNode);
        fn_node.* = .{
            .line = line,
            .column = col,
            .resolved_type = null,
            .expected_type = null,
            .data = .{ .fun_decl = .{
                .annotations = &.{},
                .modifiers = &[_]ast.TokenType{.kw_implement},
                .name = d.name,
                .generic_params = &[_][]const u8{},
                .params = &.{},
                .type_ref = ret_tr,
                .body = try makeUnionBlock(self, line, col, try stmts.toOwnedSlice()),
                .is_expr_body = false,
                .resolved_c_name = null,
            } },
        };
        try registerUnionMethod(self, ud, actual_c_name, fn_node, d.ret, &.{});
    }

    var eq_stmts = ArrayList(*ASTNode).init(self.allocator);
    defer eq_stmts.deinit();
    for (ud.members) |m| {
        const cond = try makeUnionIs(self, line, col, "this", m.name);
        const casted = try makeUnionAs(self, line, col, "this", m.name);
        const other_ident = try makeIdent(self, line, col, "other");
        const eq_args = try self.allocator.alloc(*ASTNode, 1);
        eq_args[0] = other_ident;
        const ret_expr = if (m.scalar) |_| blk: {
            // Scalar members compare unboxed bits via `==`: the `as`
            // narrows `this` to the raw scalar, and the scalar-vs-fat
            // `==` rule unboxes union-held cells on the `other` side.
            const eq = try self.allocator.create(ASTNode);
            eq.* = .{
                .line = line,
                .column = col,
                .resolved_type = null,
                .expected_type = null,
                .data = .{ .binary_expr = .{ .left = casted, .op = .eq_eq, .right = other_ident } },
            };
            break :blk eq;
        } else blk: {
            break :blk try makeObjMethodCall(self, line, col, casted, "equals", eq_args);
        };
        try eq_stmts.append(try makeUnionIfReturn(self, line, col, cond, ret_expr));
    }
    const false_lit = try makeBoolLiteral(self, line, col, false);
    try eq_stmts.append(try makeUnionReturn(self, line, col, false_lit));
    const eq_param_tr = try makeUnionTypeRef(self, line, col, "Equatable");
    const eq_params = try self.allocator.alloc(ast.Param, 1);
    eq_params[0] = .{ .name = "other", .type_ref = eq_param_tr, .initializer = null };
    const eq_ret_tr = try makeUnionTypeRef(self, line, col, "Bool");
    const eq_node = try self.allocator.create(ASTNode);
    eq_node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .fun_decl = .{
            .annotations = &.{},
            .modifiers = &[_]ast.TokenType{ .kw_implement, .kw_operator },
            .name = "equals",
            .generic_params = &[_][]const u8{},
            .params = eq_params,
            .type_ref = eq_ret_tr,
            .body = try makeUnionBlock(self, line, col, try eq_stmts.toOwnedSlice()),
            .is_expr_body = false,
            .resolved_c_name = null,
        } },
    };
    const param_eq_type = try self.resolveTypeName("Equatable", false);
    const eq_param_types = try self.allocator.alloc(*const EiwaType, 1);
    eq_param_types[0] = param_eq_type;
    try registerUnionMethod(self, ud, actual_c_name, eq_node, "Bool", eq_param_types);
}

fn makeUnionThrowNode(self: *TypeChecker, line: usize, col: usize, msg: []const u8) !*ASTNode {    const msg_lit = try makeStringLiteral(self, line, col, msg);
    const exc_args = try self.allocator.alloc(*ASTNode, 1);
    exc_args[0] = msg_lit;
    const exc = try makeCall(self, line, col, "Exception", exc_args, &.{});
    const throw_node = try self.allocator.create(ASTNode);
    throw_node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .throw_stmt = .{ .expr = exc } },
    };
    return throw_node;
}

fn lowerUnionWire(self: *TypeChecker, name: []const u8) []const u8 {
    if (name.len == 0) return name;
    const buf = self.allocator.alloc(u8, name.len) catch return name;
    for (name, 0..) |c, i| buf[i] = std.ascii.toLower(c);
    return buf;
}

fn makeIdent(self: *TypeChecker, line: usize, col: usize, name: []const u8) !*ASTNode {
    const node = try self.allocator.create(ASTNode);
    node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .identifier = .{
                .name = name,
                .resolved_c_name = null,
            },
        },
    };
    return node;
}

fn makeStringLiteral(self: *TypeChecker, line: usize, col: usize, val: []const u8) !*ASTNode {
    const node = try self.allocator.create(ASTNode);
    node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .string_literal = val },
    };
    return node;
}

fn makeCall(self: *TypeChecker, line: usize, col: usize, callee_name: []const u8, args: []const *ASTNode, type_args: []const *const ast.ASTTypeRef) !*ASTNode {
    const callee = try makeIdent(self, line, col, callee_name);
    const node = try self.allocator.create(ASTNode);
    node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .call_expr = .{
                .callee = callee,
                .arguments = args,
                .type_args = type_args,
            },
        },
    };
    return node;
}

const SerdePrimitive = enum { int, double, boolean, string };

fn serdePrimitiveKind(name: []const u8) ?SerdePrimitive {
    if (std.mem.eql(u8, name, "Int")) return .int;
    if (std.mem.eql(u8, name, "Double")) return .double;
    if (std.mem.eql(u8, name, "Bool")) return .boolean;
    if (std.mem.eql(u8, name, "String")) return .string;
    return null;
}

fn serdeBoxFn(kind: SerdePrimitive, nullable: bool) []const u8 {
    return switch (kind) {
        .int => if (nullable) "boxNullableInt" else "SerdeInt",
        .double => if (nullable) "boxNullableDouble" else "SerdeDouble",
        .boolean => if (nullable) "boxNullableBool" else "SerdeBool",
        .string => if (nullable) "boxNullableString" else "SerdeString",
    };
}

fn serdeCloneDefault(self: *TypeChecker, prop: *const ast.ClassProp, init_orig: *ASTNode) anyerror!*ASTNode {
    const cloned = try self.cloneNode(init_orig);
    if (cloned.expected_type == null) {
        if (prop.resolved_type) |rt| {
            cloned.expected_type = rt;
        } else if (self.resolveHintTypeRef(prop.type_ref)) |rt| {
            cloned.expected_type = rt;
        }
    }
    return cloned;
}

fn serdeMissingCheck(self: *TypeChecker, node: *ASTNode, prop: *const ast.ClassProp) anyerror!*ASTNode {
    const cond_obj = try makeIdent(self, node.line, node.column, "obj");
    const cond_key = try makeStringLiteral(self, node.line, node.column, serdeWireName(prop));
    const cond_get_args = try self.allocator.alloc(*ASTNode, 1);
    cond_get_args[0] = cond_key;
    const cond_get = try makeObjMethodCall(self, node.line, node.column, cond_obj, "get", cond_get_args);
    const check_args = try self.allocator.alloc(*ASTNode, 1);
    check_args[0] = cond_get;
    return try makeCall(self, node.line, node.column, "isMissingOrNull", check_args, &.{});
}

fn serdeRequireCheck(self: *TypeChecker, node: *ASTNode, prop: *const ast.ClassProp, type_name: []const u8) anyerror!*ASTNode {
    const cond = try serdeMissingCheck(self, node, prop);
    const msg = try std.fmt.allocPrint(self.allocator, "Missing required field '{s}' for type '{s}'", .{ serdeWireName(prop), type_name });
    const msg_lit = try makeStringLiteral(self, node.line, node.column, msg);
    const exc_args = try self.allocator.alloc(*ASTNode, 1);
    exc_args[0] = msg_lit;
    const exc = try makeCall(self, node.line, node.column, "Exception", exc_args, &.{});
    const throw_node = try self.allocator.create(ASTNode);
    throw_node.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .throw_stmt = .{
                .expr = exc,
            },
        },
    };
    const if_node = try self.allocator.create(ASTNode);
    if_node.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .if_expr = .{
                .condition = cond,
                .then_branch = throw_node,
                .else_branch = null,
                .is_value = false,
            },
        },
    };
    return if_node;
}

fn serdeNullLiteral(self: *TypeChecker, node: *ASTNode) anyerror!*ASTNode {
    const null_lit = try self.allocator.create(ASTNode);
    null_lit.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = null,
        .expected_type = null,
        .data = .null_literal,
    };
    return null_lit;
}

fn serdeArgWithDefault(self: *TypeChecker, node: *ASTNode, prop: *const ast.ClassProp, conv: *ASTNode) anyerror!*ASTNode {
    const init_orig = prop.initializer orelse return conv;
    const init_expr = try serdeCloneDefault(self, prop, init_orig);
    // A declared default covers both absence and explicit null on the wire.
    const cond = try serdeMissingCheck(self, node, prop);
    const if_node = try self.allocator.create(ASTNode);
    if_node.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .if_expr = .{
                .condition = cond,
                .then_branch = init_expr,
                .else_branch = conv,
                .is_value = true,
            },
        },
    };
    return if_node;
}

fn serdeDeserializePrimitive(self: *TypeChecker, line: usize, col: usize, obj_ident: *ASTNode, key_lit: *ASTNode, kind: SerdePrimitive, nullable: bool) anyerror!*ASTNode {    if (nullable) {
        const conv_fn: []const u8 = switch (kind) {
            .int => "asNullableInt",
            .double => "asNullableDouble",
            .boolean => "asNullableBool",
            .string => "asNullableString",
        };
        const get_args = try self.allocator.alloc(*ASTNode, 1);
        get_args[0] = key_lit;
        const raw_field_call = try makeObjMethodCall(self, line, col, obj_ident, "get", get_args);
        const conv_args = try self.allocator.alloc(*ASTNode, 1);
        conv_args[0] = raw_field_call;
        return try makeCall(self, line, col, conv_fn, conv_args, &.{});
    }
    const get_fn: []const u8 = switch (kind) {
        .int => "getInt",
        .double => "getDouble",
        .boolean => "getBool",
        .string => "getString",
    };
    const get_args = try self.allocator.alloc(*ASTNode, 1);
    get_args[0] = key_lit;
    return try makeObjMethodCall(self, line, col, obj_ident, get_fn, get_args);
}

fn serdeBoxNullableChild(self: *TypeChecker, line: usize, col: usize, field_name: []const u8) anyerror!*ASTNode {
    const cond_ident = try makeIdent(self, line, col, field_name);
    const null_lit = try self.allocator.create(ASTNode);
    null_lit.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .null_literal,
    };
    const cond = try self.allocator.create(ASTNode);
    cond.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .binary_expr = .{
                .left = cond_ident,
                .op = .eq_eq,
                .right = null_lit,
            },
        },
    };
    const ser_null = try makeCall(self, line, col, "SerdeNull", &.{}, &.{});
    const else_ident = try makeIdent(self, line, col, field_name);
    const unwrap = try self.allocator.create(ASTNode);
    unwrap.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .unary_expr = .{
                .operator = .bang_bang,
                .operand = else_ident,
            },
        },
    };
    const get_ser = try self.allocator.create(ASTNode);
    get_ser.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .get_expr = .{
                .object = unwrap,
                .name = "serialize",
                .is_safe = false,
            },
        },
    };
    const ser_call = try self.allocator.create(ASTNode);
    ser_call.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .call_expr = .{
                .callee = get_ser,
                .arguments = &.{},
                .type_args = &.{},
            },
        },
    };
    const if_node = try self.allocator.create(ASTNode);
    if_node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .if_expr = .{
                .condition = cond,
                .then_branch = ser_null,
                .else_branch = ser_call,
                .is_value = true,
            },
        },
    };
    return if_node;
}

fn serdeBoxFor(self: *TypeChecker, line: usize, col: usize, tr: *const ast.ASTTypeRef, field_name: []const u8) anyerror!?*ASTNode {
    const field_ident = try makeIdent(self, line, col, field_name);
    const name = tr.name;

    if (serdePrimitiveKind(name)) |kind| {
        const args = try self.allocator.alloc(*ASTNode, 1);
        args[0] = field_ident;
        return try makeCall(self, line, col, serdeBoxFn(kind, tr.is_nullable), args, &.{});
    }
    if (tr.is_nullable) {
        if (tr.generic_args.len == 0 and self.implementsContract(name, "Serializable")) {
            return try serdeBoxNullableChild(self, line, col, field_name);
        }
        return null;
    }
    if (std.mem.eql(u8, name, "List") and tr.generic_args.len == 1) {
        const elem_tr = tr.generic_args[0];
        if (elem_tr.is_nullable) return null;

        const elem_name = elem_tr.name;
        var list_wrapper_name: ?[]const u8 = null;
        var needs_generic = false;

        if (std.mem.eql(u8, elem_name, "Int")) {
            list_wrapper_name = "SerdeIntList";
        } else if (std.mem.eql(u8, elem_name, "Double")) {
            list_wrapper_name = "SerdeDoubleList";
        } else if (std.mem.eql(u8, elem_name, "Bool")) {
            list_wrapper_name = "SerdeBoolList";
        } else if (std.mem.eql(u8, elem_name, "String")) {
            list_wrapper_name = "SerdeStringList";
        } else if (self.implementsContract(elem_name, "Serializable") or isSerdeUnion(self, elem_name)) {
            list_wrapper_name = "SerdeObjectList";
            needs_generic = true;
            if (serdeUnionCName(self, elem_name)) |uc| {
                try requireUnionSerializeOrder(self, line, col, uc, elem_name);
            }
        } else if (closedUnionOfRef(self, elem_tr)) |ut| {
            list_wrapper_name = "SerdeObjectList";
            needs_generic = true;
            _ = try ensureAnonSerialize(self, field_ident, ut);
        }

        if (list_wrapper_name) |wrapper| {
            const list_args = try self.allocator.alloc(*ASTNode, 1);
            list_args[0] = field_ident;

            var call_type_args: []const *const ast.ASTTypeRef = &.{};
            if (needs_generic) {
                const mono_elem_tr = if (closedUnionOfRef(self, elem_tr) != null)
                    try self.cloneTypeRef(elem_tr)
                else blk: {
                    const flat = try self.allocator.create(ast.ASTTypeRef);
                    flat.* = .{
                        .name = elem_name,
                        .generic_args = &.{},
                        .is_array = false,
                        .is_nullable = false,
                    };
                    break :blk flat;
                };
                const t_args = try self.allocator.alloc(*const ast.ASTTypeRef, 1);
                t_args[0] = mono_elem_tr;
                call_type_args = t_args;
            }

            const list_inner_call = try makeCall(self, line, col, wrapper, list_args, call_type_args);
            const wrapper_args = try self.allocator.alloc(*ASTNode, 1);
            wrapper_args[0] = list_inner_call;
            return try makeCall(self, line, col, "SerdeListValue", wrapper_args, &.{});
        }
    } else if (std.mem.eql(u8, name, "Map") and tr.generic_args.len == 2) {
        // Map-shaped objects only survive JSON with string keys.
        const key_tr = tr.generic_args[0];
        const val_tr = tr.generic_args[1];
        if (key_tr.is_nullable or !std.mem.eql(u8, key_tr.name, "String")) return null;
        if (val_tr.is_nullable) return null;

        const val_name = val_tr.name;
        const x_ident = try makeIdent(self, line, col, "x");
        var box_expr: ?*ASTNode = null;
        if (std.mem.eql(u8, val_name, "Int") or std.mem.eql(u8, val_name, "Double") or std.mem.eql(u8, val_name, "Bool") or std.mem.eql(u8, val_name, "String")) {
            const box_fn: []const u8 = if (std.mem.eql(u8, val_name, "Int")) "SerdeInt" else if (std.mem.eql(u8, val_name, "Double")) "SerdeDouble" else if (std.mem.eql(u8, val_name, "Bool")) "SerdeBool" else "SerdeString";
            const box_args = try self.allocator.alloc(*ASTNode, 1);
            box_args[0] = x_ident;
            box_expr = try makeCall(self, line, col, box_fn, box_args, &.{});
        } else if (val_tr.generic_args.len == 0 and (self.implementsContract(val_name, "Serializable") or isSerdeUnion(self, val_name) or closedUnionOfRef(self, val_tr) != null)) {
            if (serdeUnionCName(self, val_name)) |uc| {
                try requireUnionSerializeOrder(self, line, col, uc, val_name);
            } else if (closedUnionOfRef(self, val_tr)) |ut| {
                _ = try ensureAnonSerialize(self, x_ident, ut);
            }
            const get_ser = try self.allocator.create(ASTNode);
            get_ser.* = .{
                .line = line,
                .column = col,
                .resolved_type = null,
                .expected_type = null,
                .data = .{
                    .get_expr = .{
                        .object = x_ident,
                        .name = "serialize",
                        .is_safe = false,
                    },
                },
            };
            const ser_call = try self.allocator.create(ASTNode);
            ser_call.* = .{
                .line = line,
                .column = col,
                .resolved_type = null,
                .expected_type = null,
                .data = .{
                    .call_expr = .{
                        .callee = get_ser,
                        .arguments = &.{},
                        .type_args = &.{},
                    },
                },
            };
            box_expr = ser_call;
        }
        const be = box_expr orelse return null;
        const val_type_ref = if (closedUnionOfRef(self, val_tr) != null)
            try self.cloneTypeRef(val_tr)
        else blk: {
            const flat = try self.allocator.create(ast.ASTTypeRef);
            flat.* = .{
                .name = val_name,
                .generic_args = &.{},
                .is_array = false,
                .is_nullable = false,
            };
            break :blk flat;
        };
        const lambda_params = try self.allocator.alloc(ast.Param, 1);
        lambda_params[0] = .{
            .name = "x",
            .type_ref = val_type_ref,
            .initializer = null,
        };
        const lambda_body = try self.allocator.alloc(*ASTNode, 1);
        lambda_body[0] = be;
        const lambda_node = try self.allocator.create(ASTNode);
        lambda_node.* = .{
            .line = line,
            .column = col,
            .resolved_type = null,
            .expected_type = null,
            .data = .{
                .lambda_expr = .{
                    .params = lambda_params,
                    .body = lambda_body,
                },
            },
        };
        const map_args = try self.allocator.alloc(*ASTNode, 2);
        map_args[0] = field_ident;
        map_args[1] = lambda_node;
        const t_args = try self.allocator.alloc(*const ast.ASTTypeRef, 1);
        t_args[0] = val_tr;
        return try makeCall(self, line, col, "serializeStringMap", map_args, t_args);
    } else if (self.implementsContract(name, "Serializable") or isSerdeUnion(self, name) or closedUnionOfRef(self, tr) != null) {
        if (serdeUnionCName(self, name)) |uc| {
            try requireUnionSerializeOrder(self, line, col, uc, name);
        }
        if (closedUnionOfRef(self, tr)) |ut| {
            _ = try ensureAnonSerialize(self, field_ident, ut);
        }
        const get_ser = try self.allocator.create(ASTNode);
        get_ser.* = .{
            .line = line,
            .column = col,
            .resolved_type = null,
            .expected_type = null,
            .data = .{
                .get_expr = .{
                    .object = field_ident,
                    .name = "serialize",
                    .is_safe = false,
                },
            },
        };
        const ser_call = try self.allocator.create(ASTNode);
        ser_call.* = .{
            .line = line,
            .column = col,
            .resolved_type = null,
            .expected_type = null,
            .data = .{
                .call_expr = .{
                    .callee = get_ser,
                    .arguments = &.{},
                    .type_args = &.{},
                },
            },
        };
        return ser_call;
    }

    return null;
}

pub fn injectAutoContractsAndSkills(self: *TypeChecker, c: anytype) !void {
    if (std.mem.eql(u8, c.name, "Pointer")) return;

    for (auto_injected_contracts) |contract_name| {
        var exists = false;
        for (c.contracts) |existing| {
            if (std.mem.eql(u8, existing, contract_name)) {
                exists = true;
                break;
            }
        }
        if (!exists) {
            var new_contracts = try self.allocator.alloc([]const u8, c.contracts.len + 1);
            for (c.contracts, 0..) |item, i| {
                new_contracts[i] = item;
            }
            new_contracts[c.contracts.len] = contract_name;
            c.contracts = new_contracts;
        }
    }

    // Scope<T> is injected universally (incl. std.core primitives) — every type
    // gets Kotlin-style scope functions with T bound to itself (ADR 40).
    {
        var scope_exists = false;
        for (c.skills) |existing| {
            if (std.mem.eql(u8, existing, "Scope")) {
                scope_exists = true;
                break;
            }
        }
        if (!scope_exists) {
            var new_skills = try self.allocator.alloc([]const u8, c.skills.len + 1);
            for (c.skills, 0..) |item, i| {
                new_skills[i] = item;
            }
            new_skills[c.skills.len] = "Scope";
            c.skills = new_skills;
        }
    }

    const basename = std.fs.path.basename(self.filename);
    if (!std.mem.eql(u8, basename, "core.ei")) {
        for (auto_injected_skills) |skill_name| {
            var exists = false;
            for (c.skills) |existing| {
                if (std.mem.eql(u8, existing, skill_name)) {
                    exists = true;
                    break;
                }
            }
            if (!exists) {
                var new_skills = try self.allocator.alloc([]const u8, c.skills.len + 1);
                for (c.skills, 0..) |item, i| {
                    new_skills[i] = item;
                }
                new_skills[c.skills.len] = skill_name;
                c.skills = new_skills;
            }
        }
    }
}

fn makePlus(self: *TypeChecker, line: usize, col: usize, left: *ASTNode, right: *ASTNode) !*ASTNode {
    const node = try self.allocator.create(ASTNode);
    node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .binary_expr = .{
                .op = .plus,
                .left = left,
                .right = right,
            },
        },
    };
    return node;
}

fn makeBinaryOp(self: *TypeChecker, line: usize, col: usize, op: ast.TokenType, left: *ASTNode, right: *ASTNode) !*ASTNode {
    const node = try self.allocator.create(ASTNode);
    node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .binary_expr = .{
                .op = op,
                .left = left,
                .right = right,
            },
        },
    };
    return node;
}

fn makeIntLiteral(self: *TypeChecker, line: usize, col: usize, val: i64) !*ASTNode {
    const node = try self.allocator.create(ASTNode);
    node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .int_literal = val },
    };
    return node;
}

fn makeBoolLiteral(self: *TypeChecker, line: usize, col: usize, val: bool) !*ASTNode {
    const node = try self.allocator.create(ASTNode);
    node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .bool_literal = val },
    };
    return node;
}

fn makeMemberAccess(self: *TypeChecker, line: usize, col: usize, obj_name: []const u8, prop_name: []const u8) !*ASTNode {
    const obj_ident = try makeIdent(self, line, col, obj_name);
    const node = try self.allocator.create(ASTNode);
    node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .get_expr = .{
                .object = obj_ident,
                .name = prop_name,
                .is_safe = false,
            },
        },
    };
    return node;
}

fn makeMemberCall(self: *TypeChecker, line: usize, col: usize, obj_name: []const u8, prop_name: []const u8, method_name: []const u8, is_safe: bool) !*ASTNode {
    const member_acc = try makeMemberAccess(self, line, col, obj_name, prop_name);
    const callee = try self.allocator.create(ASTNode);
    callee.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .get_expr = .{
                .object = member_acc,
                .name = method_name,
                .is_safe = is_safe,
            },
        },
    };
    const node = try self.allocator.create(ASTNode);
    node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .call_expr = .{
                .callee = callee,
                .arguments = &.{},
                .type_args = &.{},
            },
        },
    };
    return node;
}

/// Skips properties the emitter cannot dispatch a method on (multi-variant
/// unions, nullable Void/Function/Array/unions) in synthesized default
/// toString/hashCode bodies. Nullable scalars, strings, pointers and custom
/// types are NOT skipped.
fn propSkippedInGeneratedBody(prop: anytype) bool {
    if (prop.type_ref.is_array or prop.type_ref.is_function) return true;
    const resolved: ?*const EiwaType = prop.type_ref.resolved_type orelse prop.resolved_type;
    if (resolved) |rrt| {
        if (rrt.* == .Function or rrt.* == .Array) return true;
        if (rrt.* == .Union) {
            if (core.isNullable(rrt)) {
                switch (core.extractBaseType(rrt).*) {
                    .Void, .Null, .Function, .Array, .Union => return true,
                    else => {},
                }
            } else return true;
        }
    }
    if (std.mem.indexOf(u8, prop.type_ref.name, "->") != null or std.mem.startsWith(u8, prop.type_ref.name, "fun") or std.mem.eql(u8, prop.type_ref.name, "NativeArray")) return true;
    return false;
}

fn makeMemberCallOrNullFallback(self: *TypeChecker, line: usize, col: usize, obj_name: []const u8, prop: anytype, method_name: []const u8, null_fallback: *ASTNode) !*ASTNode {
    const prop_rt = prop.resolved_type orelse try self.resolveTypeRef(prop.type_ref);
    const is_ptr_type = prop.type_ref.is_nullable or core.isNullable(prop_rt);
    if (!is_ptr_type) {
        return try makeMemberCall(self, line, col, obj_name, prop.name, method_name, false);
    }

    const val_call_safe = try makeMemberCall(self, line, col, obj_name, prop.name, method_name, true);
    const elvis_node = try self.allocator.create(ASTNode);
    elvis_node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .binary_expr = .{
                .left = val_call_safe,
                .op = .elvis,
                .right = null_fallback,
            },
        },
    };
    return elvis_node;
}

fn makeIsTypeCond(self: *TypeChecker, line: usize, col: usize, type_name: []const u8) !*ASTNode {
    const tr_type = try self.resolveTypeName(type_name, false);
    const tr = try self.allocator.create(ast.ASTTypeRef);
    tr.* = .{
        .name = type_name,
        .generic_args = &.{},
        .is_array = false,
        .is_nullable = false,
        .resolved_type = tr_type,
    };
    const node = try self.allocator.create(ASTNode);
    node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .is_type_cond = .{
                .type_ref = tr,
                .is_not = false,
            },
        },
    };
    return node;
}

fn generateDefaultToString(self: *TypeChecker, node: *ASTNode, c: anytype) anyerror!void {
    if (std.mem.eql(u8, c.name, "Int") or std.mem.eql(u8, c.name, "Bool") or std.mem.eql(u8, c.name, "String") or std.mem.eql(u8, c.name, "Pointer")) return;

    for (c.methods) |m| {
        if (m.data == .fun_decl and std.mem.eql(u8, m.data.fun_decl.name, "toString")) return;
    }

    var prop_count: usize = 0;
    for (c.primary_constructor) |prop| {
        if (prop.is_property) prop_count += 1;
    }

    var body_node: *ASTNode = undefined;
    if (prop_count == 0) {
        body_node = try makeStringLiteral(self, node.line, node.column, c.name);
    } else {
        const prefix_str = try std.fmt.allocPrint(self.allocator, "{s}(", .{c.name});
        var curr_expr = try makeStringLiteral(self, node.line, node.column, prefix_str);

        var is_first = true;
        for (c.primary_constructor) |prop| {
            if (!prop.is_property) continue;
            if (propSkippedInGeneratedBody(prop)) continue;

            const label_str = try std.fmt.allocPrint(self.allocator, "{s}{s}=", .{ if (is_first) "" else ", ", prop.name });
            is_first = false;

            const label_lit = try makeStringLiteral(self, node.line, node.column, label_str);
            curr_expr = try makePlus(self, node.line, node.column, curr_expr, label_lit);

            const null_str = try makeStringLiteral(self, node.line, node.column, "null");
            const val_call = try makeMemberCallOrNullFallback(self, node.line, node.column, "this", prop, "toString", null_str);
            curr_expr = try makePlus(self, node.line, node.column, curr_expr, val_call);
        }

        if (is_first) {
            body_node = try makeStringLiteral(self, node.line, node.column, c.name);
        } else {
            const suffix_lit = try makeStringLiteral(self, node.line, node.column, ")");
            body_node = try makePlus(self, node.line, node.column, curr_expr, suffix_lit);
        }
    }

    const ret_tr = try self.allocator.create(ast.ASTTypeRef);
    ret_tr.* = .{
        .name = "String",
        .generic_args = &.{},
        .is_array = false,
        .is_nullable = false,
    };

    const method_node = try self.allocator.create(ASTNode);
    method_node.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .fun_decl = .{
                .annotations = &.{},
                .modifiers = &[_]ast.TokenType{.kw_implement},
                .name = "toString",
                .generic_params = &[_][]const u8{},
                .params = &.{},
                .type_ref = ret_tr,
                .body = body_node,
                .is_expr_body = true,
                .resolved_c_name = null,
            },
        },
    };

    var new_methods = try self.allocator.alloc(*ASTNode, c.methods.len + 1);
    for (c.methods, 0..) |m, i| {
        new_methods[i] = m;
    }
    new_methods[c.methods.len] = method_node;
    c.methods = new_methods;
}

fn generateDefaultHashCode(self: *TypeChecker, node: *ASTNode, c: anytype) anyerror!void {
    if (std.mem.eql(u8, c.name, "Int") or std.mem.eql(u8, c.name, "Bool") or std.mem.eql(u8, c.name, "String") or std.mem.eql(u8, c.name, "Pointer")) return;

    for (c.methods) |m| {
        if (m.data == .fun_decl and std.mem.eql(u8, m.data.fun_decl.name, "hashCode")) return;
    }

    var prop_count: usize = 0;
    for (c.primary_constructor) |prop| {
        if (prop.is_property) prop_count += 1;
    }

    var body_node: *ASTNode = undefined;
    if (prop_count == 0) {
        body_node = try makeIntLiteral(self, node.line, node.column, 0);
    } else {
        var curr_expr: ?*ASTNode = null;
        for (c.primary_constructor) |prop| {
            if (!prop.is_property) continue;
            if (propSkippedInGeneratedBody(prop)) continue;

            const zero_int = try makeIntLiteral(self, node.line, node.column, 0);
            const hc_call = try makeMemberCallOrNullFallback(self, node.line, node.column, "this", prop, "hashCode", zero_int);
            if (curr_expr == null) {
                curr_expr = hc_call;
            } else {
                curr_expr = try makeBinaryOp(self, node.line, node.column, .plus, curr_expr.?, hc_call);
            }
        }
        body_node = if (curr_expr) |expr| expr else try makeIntLiteral(self, node.line, node.column, 0);
    }

    const ret_tr_2 = try self.allocator.create(ast.ASTTypeRef);
    ret_tr_2.* = .{
        .name = "Int",
        .generic_args = &.{},
        .is_array = false,
        .is_nullable = false,
    };

    const method_node = try self.allocator.create(ASTNode);
    method_node.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .fun_decl = .{
                .annotations = &.{},
                .modifiers = &[_]ast.TokenType{.kw_implement},
                .name = "hashCode",
                .generic_params = &[_][]const u8{},
                .params = &.{},
                .type_ref = ret_tr_2,
                .body = body_node,
                .is_expr_body = true,
                .resolved_c_name = null,
            },
        },
    };

    var new_methods = try self.allocator.alloc(*ASTNode, c.methods.len + 1);
    for (c.methods, 0..) |m, i| {
        new_methods[i] = m;
    }
    new_methods[c.methods.len] = method_node;
    c.methods = new_methods;
}

fn generateDefaultEquals(self: *TypeChecker, node: *ASTNode, c: anytype) anyerror!void {
    if (std.mem.eql(u8, c.name, "Int") or std.mem.eql(u8, c.name, "Bool") or std.mem.eql(u8, c.name, "String") or std.mem.eql(u8, c.name, "Pointer")) return;

    for (c.methods) |m| {
        if (m.data == .fun_decl and std.mem.eql(u8, m.data.fun_decl.name, "equals")) return;
    }

    var prop_count: usize = 0;
    for (c.primary_constructor) |prop| {
        if (!prop.is_property) continue;
        if (prop.type_ref.is_array or prop.type_ref.is_function or (prop.type_ref.resolved_type != null and (prop.type_ref.resolved_type.?.* == .Function or prop.type_ref.resolved_type.?.* == .Array)) or std.mem.indexOf(u8, prop.type_ref.name, "->") != null or std.mem.startsWith(u8, prop.type_ref.name, "fun") or std.mem.eql(u8, prop.type_ref.name, "NativeArray")) continue;
        prop_count += 1;
    }

    const param_eq_type = try self.resolveTypeName("Equatable", false);
    const resolved_c_name = c.resolved_c_name orelse c.name;
    var case_then_body: *ASTNode = undefined;
    if (prop_count == 0) {
        case_then_body = try makeBoolLiteral(self, node.line, node.column, true);
    } else {
        var curr_expr: ?*ASTNode = null;
        const bool_type = try self.resolveTypeName("Bool", false);
        const c_type = try self.resolveTypeName(resolved_c_name, false);
        const this_ident = try makeIdent(self, node.line, node.column, "this");
        this_ident.resolved_type = c_type;
        const other_ident = try makeIdent(self, node.line, node.column, "other");
        other_ident.resolved_type = param_eq_type;
        const c_tr = try self.allocator.create(ast.ASTTypeRef);
        c_tr.* = .{
            .name = resolved_c_name,
            .generic_args = &.{},
            .is_array = false,
            .is_nullable = false,
            .resolved_type = c_type,
        };
        const other_casted = try self.allocator.create(ASTNode);
        other_casted.* = .{
            .line = node.line,
            .column = node.column,
            .resolved_type = c_type,
            .expected_type = null,
            .data = .{
                .as_expr = .{
                    .value = other_ident,
                    .type_ref = c_tr,
                },
            },
        };
        for (c.primary_constructor) |prop| {
            if (!prop.is_property) continue;
            if (prop.type_ref.is_array or prop.type_ref.is_function or (prop.type_ref.resolved_type != null and (prop.type_ref.resolved_type.?.* == .Function or prop.type_ref.resolved_type.?.* == .Array)) or std.mem.indexOf(u8, prop.type_ref.name, "->") != null or std.mem.startsWith(u8, prop.type_ref.name, "fun") or std.mem.eql(u8, prop.type_ref.name, "NativeArray")) continue;

            var prop_rt = prop.resolved_type;
            if (prop_rt == null) {
                prop_rt = self.resolveTypeRef(prop.type_ref) catch null;
            }
            const this_prop = try self.allocator.create(ASTNode);
            this_prop.* = .{
                .line = node.line,
                .column = node.column,
                .resolved_type = prop_rt,
                .expected_type = null,
                .data = .{
                    .get_expr = .{
                        .object = this_ident,
                        .name = prop.name,
                        .is_safe = false,
                        .resolved_c_name = resolved_c_name,
                    },
                },
            };
            const other_prop = try self.allocator.create(ASTNode);
            other_prop.* = .{
                .line = node.line,
                .column = node.column,
                .resolved_type = prop_rt,
                .expected_type = null,
                .data = .{
                    .get_expr = .{
                        .object = other_casted,
                        .name = prop.name,
                        .is_safe = false,
                        .resolved_c_name = resolved_c_name,
                    },
                },
            };
            const eq_expr = try makeBinaryOp(self, node.line, node.column, .eq_eq, this_prop, other_prop);
            eq_expr.resolved_type = bool_type;

            if (curr_expr == null) {
                curr_expr = eq_expr;
            } else {
                curr_expr = try makeBinaryOp(self, node.line, node.column, .and_and, curr_expr.?, eq_expr);
                curr_expr.?.resolved_type = bool_type;
            }
        }
        case_then_body = if (curr_expr) |expr| expr else try makeBoolLiteral(self, node.line, node.column, true);
    }

    const is_cond = try makeIsTypeCond(self, node.line, node.column, resolved_c_name);
    const conds = try self.allocator.alloc(*ASTNode, 1);
    conds[0] = is_cond;

    const case_is = ast.WhenCase{
        .conds = conds,
        .body = case_then_body,
        .is_else = false,
    };

    const case_else = ast.WhenCase{
        .conds = &.{},
        .body = try makeBoolLiteral(self, node.line, node.column, false),
        .is_else = true,
    };

    const cases = try self.allocator.alloc(ast.WhenCase, 2);
    cases[0] = case_is;
    cases[1] = case_else;

    const subj = try makeIdent(self, node.line, node.column, "other");
    subj.resolved_type = param_eq_type;
    const bool_type = try self.resolveTypeName("Bool", false);
    const when_body = try self.allocator.create(ASTNode);
    when_body.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = bool_type,
        .expected_type = null,
        .data = .{
            .when_expr = .{
                .subject = subj,
                .cases = cases,
            },
        },
    };

    const param_tr = try self.allocator.create(ast.ASTTypeRef);
    param_tr.* = .{
        .name = "Equatable",
        .generic_args = &.{},
        .is_array = false,
        .is_nullable = false,
        .resolved_type = param_eq_type,
    };

    const ret_tr = try self.allocator.create(ast.ASTTypeRef);
    ret_tr.* = .{
        .name = "Bool",
        .generic_args = &.{},
        .is_array = false,
        .is_nullable = false,
        .resolved_type = bool_type,
    };

    const params = try self.allocator.alloc(ast.Param, 1);
    params[0] = .{
        .name = "other",
        .type_ref = param_tr,
        .initializer = null,
    };

    const fn_t = try self.allocator.create(EiwaType);
    fn_t.* = .{
        .Function = .{
            .params = try self.allocator.dupe(*const EiwaType, &.{param_eq_type}),
            .return_type = bool_type,
            .c_name = try std.fmt.allocPrint(self.allocator, "{s}_equals", .{c.name}),
        },
    };

    const method_node = try self.allocator.create(ASTNode);
    method_node.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = fn_t,
        .expected_type = null,
        .data = .{
            .fun_decl = .{
                .annotations = &.{},
                .modifiers = &[_]ast.TokenType{ .kw_implement, .kw_operator },
                .name = "equals",
                .generic_params = &[_][]const u8{},
                .params = params,
                .type_ref = ret_tr,
                .body = when_body,
                .is_expr_body = true,
                .resolved_c_name = null,
            },
        },
    };

    var new_methods = try self.allocator.alloc(*ASTNode, c.methods.len + 1);
    for (c.methods, 0..) |m, i| {
        new_methods[i] = m;
    }
    new_methods[c.methods.len] = method_node;
    c.methods = new_methods;
}

/// Wire name of a serializable property: `@Alias("wire_name")` when present,
/// otherwise the property name. Format-agnostic — used identically by the
/// generated serialize (SerdeField name) and deserialize (lookup key), so
/// JSON, YAML and any other SerdeValue-based format stay transparent.
fn serdeUnionCName(self: *TypeChecker, name: []const u8) ?[]const u8 {
    const actual = self.alias_map.get(name) orelse name;
    if (self.unions_ast.contains(actual)) return actual;
    return null;
}

fn isSerdeUnion(self: *TypeChecker, name: []const u8) bool {
    return serdeUnionCName(self, name) != null;
}

fn unionHasSerialize(self: *TypeChecker, union_c: []const u8) bool {
    const u = self.unions_ast.get(union_c) orelse return false;
    for (u.data.union_decl.methods) |m| {
        if (m.data == .fun_decl and std.mem.eql(u8, m.data.fun_decl.name, "serialize")) return true;
    }
    return false;
}

fn unionHasDeserialize(self: *TypeChecker, union_c: []const u8) bool {
    const o = self.objects_ast.get(union_c) orelse return false;
    for (o.data.object_decl.members) |m| {
        if (m.data == .fun_decl and std.mem.eql(u8, m.data.fun_decl.name, "deserialize")) return true;
    }
    return false;
}

fn requireUnionSerializeOrder(self: *TypeChecker, line: usize, col: usize, union_c: []const u8, union_src: []const u8) anyerror!void {
    if (!unionHasSerialize(self, union_c)) {
        self.reportError(line, col, "TypeError: union '{s}' must be declared before use so its serializers exist.", .{union_src});
        return error.TypeError;
    }
}

fn requireUnionDeserializeOrder(self: *TypeChecker, line: usize, col: usize, union_c: []const u8, union_src: []const u8) anyerror!void {
    if (!unionHasDeserialize(self, union_c)) {
        self.reportError(line, col, "TypeError: union '{s}' must be declared before use so its deserializers exist.", .{union_src});
        return error.TypeError;
    }
}

/// Closed-union type behind a TypeRef (nullability stripped), or null.
/// Resolution failures fall through to the legacy paths — do not report here.
fn closedUnionOfRef(self: *TypeChecker, tr: *const ast.ASTTypeRef) ?*const EiwaType {
    const rt = self.resolveTypeRef(tr) catch return null;
    const stripped = type_system.stripNull(rt);
    if (core.isClosedUnionShape(self, stripped)) return stripped;
    return null;
}

fn serdeWireName(prop: anytype) []const u8 {
    for (prop.annotations) |ann| {
        if (std.mem.eql(u8, ann.name, "Alias") and ann.arguments.len > 0) {
            return ann.arguments[0];
        }
    }
    return prop.name;
}

fn generateSerdeFields(self: *TypeChecker, node: *ASTNode, c: anytype) anyerror!void {
    if (!self.implementsContract(c.name, "Serializable")) return;

    var has_serialize = false;
    var has_serde_fields = false;
    for (c.methods) |m| {
        if (m.data == .fun_decl) {
            if (std.mem.eql(u8, m.data.fun_decl.name, "serialize")) has_serialize = true;
            if (std.mem.eql(u8, m.data.fun_decl.name, "serdeFields")) has_serde_fields = true;
        }
    }

    if (has_serialize and has_serde_fields) return;

    const serde_val_type_ref = try self.allocator.create(ast.ASTTypeRef);
    serde_val_type_ref.* = .{
        .name = "SerdeValue",
        .generic_args = &.{},
        .is_array = false,
        .is_nullable = false,
    };

    if (std.mem.startsWith(u8, c.name, "collections_List_") or std.mem.startsWith(u8, c.name, "List_")) {
        if (!has_serialize) {
            var wrapper_name: ?[]const u8 = null;
            if (std.mem.endsWith(u8, c.name, "_core_Int") or std.mem.endsWith(u8, c.name, "_Int")) {
                wrapper_name = "SerdeIntList";
            } else if (std.mem.endsWith(u8, c.name, "_core_Double") or std.mem.endsWith(u8, c.name, "_Double")) {
                wrapper_name = "SerdeDoubleList";
            } else if (std.mem.endsWith(u8, c.name, "_core_Bool") or std.mem.endsWith(u8, c.name, "_Bool")) {
                wrapper_name = "SerdeBoolList";
            } else if (std.mem.endsWith(u8, c.name, "_core_String") or std.mem.endsWith(u8, c.name, "_String")) {
                wrapper_name = "SerdeStringList";
            } else {
                var elem_type_name: ?[]const u8 = null;
                if (std.mem.indexOf(u8, c.name, "List_")) |idx| {
                    elem_type_name = c.name[idx + 5 ..];
                }
                if (elem_type_name) |etn| {
                    if (!std.mem.endsWith(u8, etn, "Opt") and self.implementsContract(etn, "Serializable")) {
                        wrapper_name = "SerdeObjectList";
                    }
                }
            }

            const chosen_wrapper = wrapper_name orelse "SerdeGenericList";

            const this_ident = try self.allocator.create(ASTNode);
            this_ident.* = .{
                .line = node.line,
                .column = node.column,
                .resolved_type = null,
                .data = .{ .identifier = .{ .name = "this", .resolved_c_name = "this", .is_class_property = false } },
            };

            const list_args = try self.allocator.alloc(*ASTNode, 1);
            list_args[0] = this_ident;

            const list_inner_call = try makeCall(self, node.line, node.column, chosen_wrapper, list_args, &.{});
            const wrapper_args = try self.allocator.alloc(*ASTNode, 1);
            wrapper_args[0] = list_inner_call;
            const list_val = try makeCall(self, node.line, node.column, "SerdeListValue", wrapper_args, &.{});

            const method_node = try self.allocator.create(ASTNode);
            method_node.* = .{
                .line = node.line,
                .column = node.column,
                .resolved_type = null,
                .expected_type = null,
                .data = .{
                    .fun_decl = .{
                        .annotations = &.{},
                        .modifiers = &[_]ast.TokenType{.kw_implement},
                        .name = "serialize",
                        .generic_params = &[_][]const u8{},
                        .params = &.{},
                        .type_ref = serde_val_type_ref,
                        .body = list_val,
                        .is_expr_body = true,
                        .resolved_c_name = null,
                    },
                },
            };

            var new_methods = try self.allocator.alloc(*ASTNode, c.methods.len + 1);
            for (c.methods, 0..) |m, i| {
                new_methods[i] = m;
            }
            new_methods[c.methods.len] = method_node;
            c.methods = new_methods;
        }
        return;
    }

    var elems = ArrayList(*ASTNode).init(self.allocator);
    defer elems.deinit();

    for (c.primary_constructor) |prop| {
        if (!prop.is_property) continue;

        const boxed = try serdeBoxFor(self, node.line, node.column, prop.type_ref, prop.name) orelse continue;
        const field_args = try self.allocator.alloc(*ASTNode, 2);
        field_args[0] = try makeStringLiteral(self, node.line, node.column, serdeWireName(&prop));
        field_args[1] = boxed;

        const serde_field_call = try makeCall(self, node.line, node.column, "SerdeField", field_args, &.{});
        try elems.append(serde_field_call);
    }

    const serde_field_type = try self.resolveTypeName("SerdeField", false);
    const list_c_name = self.alias_map.get("List") orelse "List";
    var mangled = ArrayList(u8).init(self.allocator);
    try mangled.appendSlice(list_c_name);
    try mangled.appendSlice("_");
    try serde_field_type.formatSafe(mangled.writer());
    const mangled_name = try mangled.toOwnedSlice();
    const list_serde_field_type = try self.allocator.create(EiwaType);
    list_serde_field_type.* = .{ .Custom = self.alias_map.get(mangled_name) orelse mangled_name };

    const arr_elements = try elems.toOwnedSlice();

    const arr_node = try self.allocator.create(ASTNode);
    arr_node.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = null,
        .expected_type = list_serde_field_type,
        .data = .{
            .array_literal = .{
                .elements = arr_elements,
            },
        },
    };

    var to_add = [_]?*ASTNode{ null, null };
    var added_count: usize = 0;

    if (!has_serde_fields) {
        const sf_type_ref = try self.allocator.create(ast.ASTTypeRef);
        sf_type_ref.* = .{
            .name = "SerdeField",
            .generic_args = &.{},
            .is_array = false,
            .is_nullable = false,
        };
        const list_ret_type_args = try self.allocator.alloc(*const ast.ASTTypeRef, 1);
        list_ret_type_args[0] = sf_type_ref;

        const list_ret_type_ref = try self.allocator.create(ast.ASTTypeRef);
        list_ret_type_ref.* = .{
            .name = "List",
            .generic_args = list_ret_type_args,
            .is_array = false,
            .is_nullable = false,
        };

        const serde_fields_node = try self.allocator.create(ASTNode);
        serde_fields_node.* = .{
            .line = node.line,
            .column = node.column,
            .resolved_type = null,
            .expected_type = null,
            .data = .{
                .fun_decl = .{
                    .annotations = &.{},
                    .modifiers = &.{},
                    .name = "serdeFields",
                    .generic_params = &[_][]const u8{},
                    .params = &.{},
                    .type_ref = list_ret_type_ref,
                    .body = arr_node,
                    .is_expr_body = true,
                    .resolved_c_name = null,
                },
            },
        };
        to_add[added_count] = serde_fields_node;
        added_count += 1;
    }

    if (!has_serialize) {
        const obj_args = try self.allocator.alloc(*ASTNode, 1);
        obj_args[0] = arr_node;
        const serde_obj_call = try makeCall(self, node.line, node.column, "SerdeObject", obj_args, &.{});

        const serialize_node = try self.allocator.create(ASTNode);
        serialize_node.* = .{
            .line = node.line,
            .column = node.column,
            .resolved_type = null,
            .expected_type = null,
            .data = .{
                .fun_decl = .{
                    .annotations = &.{},
                    .modifiers = &[_]ast.TokenType{.kw_implement},
                    .name = "serialize",
                    .generic_params = &[_][]const u8{},
                    .params = &.{},
                    .type_ref = serde_val_type_ref,
                    .body = serde_obj_call,
                    .is_expr_body = true,
                    .resolved_c_name = null,
                },
            },
        };
        to_add[added_count] = serialize_node;
        added_count += 1;
    }

    if (added_count > 0) {
        var new_methods = try self.allocator.alloc(*ASTNode, c.methods.len + added_count);
        for (c.methods, 0..) |m, i| {
            new_methods[i] = m;
        }
        for (0..added_count) |i| {
            new_methods[c.methods.len + i] = to_add[i].?;
        }
        c.methods = new_methods;
    }
}

const annot_reserved_names = [_][]const u8{
    "Primitive", "Alias", "Header", "Source", "Include", "Define", "Link",
    "Int32", "Embed", "Suspend", "Coroutine",
};

fn isAnnotHidden(name: []const u8) bool {
    return std.mem.eql(u8, name, "Primitive");
}

fn isAnnotReserved(name: []const u8) bool {
    for (annot_reserved_names) |r| {
        if (std.mem.eql(u8, name, r)) return true;
    }
    return false;
}

fn annotArgValue(ann: ast.Annotation) []const u8 {
    if (ann.arguments.len > 0) return ann.arguments[0];
    return "";
}

fn validateAnnotArity(self: *TypeChecker, node: *ASTNode, annotations: []const ast.Annotation, what: []const u8) anyerror!void {
    for (annotations) |ann| {
        if (!isAnnotReserved(ann.name) and ann.arguments.len > 1) {
            self.reportError(node.line, node.column, "TypeError: Annotation '@{s}' on {s} accepts at most one argument (got {}).", .{ ann.name, what, ann.arguments.len });
            return error.TypeError;
        }
    }
}

fn makeAnnotNull(self: *TypeChecker, line: usize, col: usize) anyerror!*ASTNode {
    const node = try self.allocator.create(ASTNode);
    node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{ .null_literal = {} },
    };
    return node;
}

fn makeAnnotEq(self: *TypeChecker, line: usize, col: usize, var_name: []const u8, lit_val: []const u8) anyerror!*ASTNode {
    const lhs = try makeIdent(self, line, col, var_name);
    const rhs = try makeStringLiteral(self, line, col, lit_val);
    const node = try self.allocator.create(ASTNode);
    node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .binary_expr = .{
                .op = .eq_eq,
                .left = lhs,
                .right = rhs,
            },
        },
    };
    return node;
}

fn makeAnnotTernary(self: *TypeChecker, line: usize, col: usize, cond: *ASTNode, then_b: *ASTNode, else_b: *ASTNode) anyerror!*ASTNode {
    const node = try self.allocator.create(ASTNode);
    node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .ternary_expr = .{
                .condition = cond,
                .then_branch = then_b,
                .else_branch = else_b,
            },
        },
    };
    return node;
}

fn makeAnnotationCall(self: *TypeChecker, line: usize, col: usize, name: []const u8, value: []const u8) anyerror!*ASTNode {
    const args = try self.allocator.alloc(*ASTNode, 2);
    args[0] = try makeStringLiteral(self, line, col, name);
    args[1] = try makeStringLiteral(self, line, col, value);
    return try makeCall(self, line, col, "Annotation", args, &.{});
}

fn makeAnnotTypeRef(self: *TypeChecker, name: []const u8, nullable: bool, generic_args: []const *const ast.ASTTypeRef) anyerror!*ast.ASTTypeRef {
    const tr = try self.allocator.create(ast.ASTTypeRef);
    tr.* = .{
        .name = name,
        .generic_args = generic_args,
        .is_array = false,
        .is_nullable = nullable,
    };
    return tr;
}

fn annotLookupChain(self: *TypeChecker, node: *ASTNode, var_name: []const u8, anns: []const ast.Annotation) anyerror!*ASTNode {
    var else_b = try makeAnnotNull(self, node.line, node.column);
    var i: usize = anns.len;
    while (i > 0) {
        i -= 1;
        const ann = anns[i];
        if (isAnnotHidden(ann.name)) continue;
        const cond = try makeAnnotEq(self, node.line, node.column, var_name, ann.name);
        const then_b = try makeAnnotationCall(self, node.line, node.column, ann.name, annotArgValue(ann));
        else_b = try makeAnnotTernary(self, node.line, node.column, cond, then_b, else_b);
    }
    return else_b;
}

fn generateAnnotMethods(self: *TypeChecker, node: *ASTNode, c: anytype) anyerror!void {
    const is_obj = comptime @hasField(@TypeOf(c.*), "members");
    if (comptime !is_obj) {
        if (!self.implementsContract(c.name, "Annotable")) return;
        if (c.generic_params.len > 0) return;
    } else {
        var has_ann = false;
        for (c.contracts) |cs| {
            const actual = self.alias_map.get(cs) orelse cs;
            if (std.mem.eql(u8, cs, "Annotable") or std.mem.eql(u8, actual, "Annotable") or std.mem.endsWith(u8, actual, "_Annotable")) {
                has_ann = true;
                break;
            }
        }
        if (!has_ann) return;
    }

    const cur_methods: []const *ASTNode = if (is_obj) c.members else c.methods;

    var has = [_]bool{false} ** 3;
    const want = [_][]const u8{ "annotation", "fieldAnnotation", "methodAnnotation" };
    for (cur_methods) |m| {
        if (m.data != .fun_decl) continue;
        for (want, 0..) |w, i| {
            if (std.mem.eql(u8, m.data.fun_decl.name, w)) has[i] = true;
        }
    }

    try validateAnnotArity(self, node, c.annotations, "type");
    if (comptime !is_obj) {
        for (c.primary_constructor) |prop| {
            if (!prop.is_property) continue;
            try validateAnnotArity(self, node, prop.annotations, "field");
        }
        for (c.body_fields) |prop| {
            try validateAnnotArity(self, node, prop.annotations, "field");
        }
    }
    for (cur_methods) |m| {
        if (m.data != .fun_decl) continue;
        var skip = false;
        for (want) |w| {
            if (std.mem.eql(u8, m.data.fun_decl.name, w)) {
                skip = true;
                break;
            }
        }
        if (skip) continue;
        try validateAnnotArity(self, m, m.data.fun_decl.annotations, "method");
    }

    const line = node.line;
    const col = node.column;

    const annot_opt_ret = try makeAnnotTypeRef(self, "Annotation", true, &.{});

    var to_add = ArrayList(*ASTNode).init(self.allocator);
    defer to_add.deinit();

    const impl_mod = try self.allocator.alloc(ast.TokenType, 1);
    impl_mod[0] = .kw_implement;

    if (!has[0]) {
        const p_tr = try makeAnnotTypeRef(self, "String", false, &.{});
        const params = try self.allocator.alloc(ast.Param, 1);
        params[0] = .{ .name = "name", .type_ref = p_tr, .initializer = null, .is_varargs = false };
        const body = try annotLookupChain(self, node, "name", c.annotations);
        const m = try self.allocator.create(ASTNode);
        m.* = .{
            .line = line, .column = col, .resolved_type = null, .expected_type = null,
            .data = .{ .fun_decl = .{
                .annotations = &.{}, .modifiers = impl_mod, .name = "annotation",
                .generic_params = &[_][]const u8{}, .params = params,
                .type_ref = annot_opt_ret, .body = body, .is_expr_body = true, .resolved_c_name = null,
            } },
        };
        try to_add.append(m);
    }

    var field_names = ArrayList([]const u8).init(self.allocator);
    defer field_names.deinit();
    var field_anns = ArrayList([]const ast.Annotation).init(self.allocator);
    defer field_anns.deinit();
    if (comptime !is_obj) {
        for (c.primary_constructor) |prop| {
            if (!prop.is_property) continue;
            try field_names.append(prop.name);
            try field_anns.append(prop.annotations);
        }
        for (c.body_fields) |prop| {
            try field_names.append(prop.name);
            try field_anns.append(prop.annotations);
        }
    }

    if (!has[1]) {
        var else_b: *ASTNode = try makeAnnotNull(self, line, col);
        var i: usize = field_names.items.len;
        while (i > 0) {
            i -= 1;
            var any_user = false;
            for (field_anns.items[i]) |ann| {
                if (!isAnnotHidden(ann.name)) {
                    any_user = true;
                    break;
                }
            }
            if (!any_user) continue;
            const cond = try makeAnnotEq(self, line, col, "field", field_names.items[i]);
            const then_b = try annotLookupChain(self, node, "name", field_anns.items[i]);
            else_b = try makeAnnotTernary(self, line, col, cond, then_b, else_b);
        }
        const params = try self.allocator.alloc(ast.Param, 2);
        const f_tr = try makeAnnotTypeRef(self, "String", false, &.{});
        const n_tr = try makeAnnotTypeRef(self, "String", false, &.{});
        params[0] = .{ .name = "field", .type_ref = f_tr, .initializer = null, .is_varargs = false };
        params[1] = .{ .name = "name", .type_ref = n_tr, .initializer = null, .is_varargs = false };
        const m = try self.allocator.create(ASTNode);
        m.* = .{
            .line = line, .column = col, .resolved_type = null, .expected_type = null,
            .data = .{ .fun_decl = .{
                .annotations = &.{}, .modifiers = impl_mod, .name = "fieldAnnotation",
                .generic_params = &[_][]const u8{}, .params = params,
                .type_ref = annot_opt_ret, .body = else_b, .is_expr_body = true, .resolved_c_name = null,
            } },
        };
        try to_add.append(m);
    }

    var meth_names = ArrayList([]const u8).init(self.allocator);
    defer meth_names.deinit();
    var meth_anns = ArrayList([]const ast.Annotation).init(self.allocator);
    defer meth_anns.deinit();
    for (cur_methods) |m| {
        if (m.data != .fun_decl) continue;
        var skip = false;
        for (want) |w| {
            if (std.mem.eql(u8, m.data.fun_decl.name, w)) {
                skip = true;
                break;
            }
        }
        if (skip) continue;
        var any_user = false;
        for (m.data.fun_decl.annotations) |ann| {
            if (!isAnnotHidden(ann.name)) {
                any_user = true;
                break;
            }
        }
        if (!any_user) continue;
        try meth_names.append(m.data.fun_decl.name);
        try meth_anns.append(m.data.fun_decl.annotations);
    }

    if (!has[2]) {
        var else_b: *ASTNode = try makeAnnotNull(self, line, col);
        var i: usize = meth_names.items.len;
        while (i > 0) {
            i -= 1;
            const cond = try makeAnnotEq(self, line, col, "method", meth_names.items[i]);
            const then_b = try annotLookupChain(self, node, "name", meth_anns.items[i]);
            else_b = try makeAnnotTernary(self, line, col, cond, then_b, else_b);
        }
        const params = try self.allocator.alloc(ast.Param, 2);
        const m_tr = try makeAnnotTypeRef(self, "String", false, &.{});
        const n_tr = try makeAnnotTypeRef(self, "String", false, &.{});
        params[0] = .{ .name = "method", .type_ref = m_tr, .initializer = null, .is_varargs = false };
        params[1] = .{ .name = "name", .type_ref = n_tr, .initializer = null, .is_varargs = false };
        const m = try self.allocator.create(ASTNode);
        m.* = .{
            .line = line, .column = col, .resolved_type = null, .expected_type = null,
            .data = .{ .fun_decl = .{
                .annotations = &.{}, .modifiers = impl_mod, .name = "methodAnnotation",
                .generic_params = &[_][]const u8{}, .params = params,
                .type_ref = annot_opt_ret, .body = else_b, .is_expr_body = true, .resolved_c_name = null,
            } },
        };
        try to_add.append(m);
    }

    if (to_add.items.len > 0) {
        const added = try to_add.toOwnedSlice();
        if (is_obj) {
            var new_members = try self.allocator.alloc(*ASTNode, cur_methods.len + added.len);
            for (cur_methods, 0..) |m, idx| new_members[idx] = m;
            for (added, 0..) |m, idx| new_members[cur_methods.len + idx] = m;
            c.members = new_members;
        } else {
            var new_methods = try self.allocator.alloc(*ASTNode, cur_methods.len + added.len);
            for (cur_methods, 0..) |m, idx| new_methods[idx] = m;
            for (added, 0..) |m, idx| new_methods[cur_methods.len + idx] = m;
            c.methods = new_methods;
        }
    }
}

fn makeObjMethodCall(self: *TypeChecker, line: usize, col: usize, obj: *ASTNode, method_name: []const u8, args: []const *ASTNode) !*ASTNode {
    const get_node = try self.allocator.create(ASTNode);
    get_node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .get_expr = .{
                .object = obj,
                .name = method_name,
                .is_safe = false,
            },
        },
    };
    const call_node = try self.allocator.create(ASTNode);
    call_node.* = .{
        .line = line,
        .column = col,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .call_expr = .{
                .callee = get_node,
                .arguments = args,
                .type_args = &.{},
            },
        },
    };
    return call_node;
}

fn isNativeArrayBackedList(c: anytype, self: *TypeChecker) bool {
    if (c.primary_constructor.len != 1) return false;
    const items_name = c.primary_constructor[0].type_ref.name;
    const base = self.alias_map.get(items_name) orelse items_name;
    return std.mem.indexOf(u8, base, "NativeArray") != null;
}

fn isMonomorphizedClass(self: *TypeChecker, type_name: []const u8) bool {
    const actual = self.alias_map.get(type_name) orelse type_name;
    const n = self.classes_ast.get(actual) orelse return false;
    if (n.data != .type_decl) return false;
    return n.data.type_decl.is_monomorphized;
}

fn emitDeserializeCompanion(self: *TypeChecker, node: *ASTNode, c: anytype, actual_c_name: []const u8, deserialize_fn: *ASTNode) anyerror!void {
    if (self.objects_ast.get(actual_c_name)) |existing_obj| {
        for (existing_obj.data.object_decl.members) |m| {
            if (m.data == .fun_decl and std.mem.eql(u8, m.data.fun_decl.name, "deserialize")) return;
        }
        var new_members = try self.allocator.alloc(*ASTNode, existing_obj.data.object_decl.members.len + 1);
        for (existing_obj.data.object_decl.members, 0..) |m, i| {
            new_members[i] = m;
        }
        new_members[existing_obj.data.object_decl.members.len] = deserialize_fn;
        existing_obj.data.object_decl.members = new_members;
        if (existing_obj.resolved_type != null) {
            var obj_scope = Scope.init(self.allocator, &self.global_scope);
            defer obj_scope.deinit();
            const old_class_name = self.current_class_name;
            const old_class_methods = self.current_class_methods;
            self.current_class_name = c.name;
            self.current_class_methods = existing_obj.data.object_decl.members;
            defer {
                self.current_class_name = old_class_name;
                self.current_class_methods = old_class_methods;
            }
            _ = try self.inferNode(deserialize_fn, &obj_scope);
        }
    } else {
        const members_slice = try self.allocator.alloc(*ASTNode, 1);
        members_slice[0] = deserialize_fn;
        const obj_node = try self.allocator.create(ASTNode);
        obj_node.* = .{
            .line = node.line,
            .column = node.column,
            .resolved_type = null,
            .expected_type = null,
            .data = .{
                .object_decl = .{
                    .annotations = &.{},
                    .name = c.name,
                    .members = members_slice,
                    .resolved_c_name = actual_c_name,
                    .contracts = &.{},
                    .skills = &.{},
                    .platform_targets = c.platform_targets,
                },
            },
        };
        try self.objects_ast.put(actual_c_name, obj_node);
        if (!std.mem.eql(u8, c.name, actual_c_name)) {
            try self.objects_ast.put(c.name, obj_node);
        }
        try self.monomorphized_nodes.append(obj_node);
    }
}

fn generateSerdeListDeserialize(self: *TypeChecker, node: *ASTNode, c: anytype, actual_c_name: []const u8) anyerror!void {
    if (!isNativeArrayBackedList(c, self)) return;

    const items_tr = c.primary_constructor[0].type_ref;
    if (items_tr.generic_args.len != 1) return;
    const elem_tr = items_tr.generic_args[0];
    if (elem_tr.is_nullable) return;
    // Nested generic containers (List<List<..>>, List<MutableList<..>>,
    // List<Map<..>>, ...) need recursive resolution; skip conservatively.
    // Any monomorphized elem is skipped; plain types (User) and
    // primitives (Int/String/...) are allowed.
    if (elem_tr.generic_args.len != 0) return;
    if (isMonomorphizedClass(self, elem_tr.name)) return;
    const elem_name = elem_tr.name;

    // Mangled names ("Awaitable_Int") also end in "_Int": classify by
    // resolved type so the converter lambda only emits for real primitives.
    const elem_resolved = self.resolveHintTypeName(elem_name, false);
    if (elem_resolved) |er| {
        if (er.* == .Custom and isMonomorphizedClass(self, er.Custom)) return;
    }
    var is_int = std.mem.eql(u8, elem_name, "Int");
    var is_double = std.mem.eql(u8, elem_name, "Double");
    var is_bool = std.mem.eql(u8, elem_name, "Bool");
    var is_string = std.mem.eql(u8, elem_name, "String");
    if (elem_resolved) |er| {
        const eb = core.extractBaseType(er);
        is_int = is_int or eb.* == .Int;
        is_double = is_double or eb.* == .Double;
        is_bool = is_bool or eb.* == .Bool;
        is_string = is_string or eb.* == .String;
    }
    const is_serializable = self.implementsContract(elem_name, "Serializable");
    if (!is_int and !is_double and !is_bool and !is_string and !is_serializable) return;

    const val_type_ref = try self.allocator.create(ast.ASTTypeRef);
    val_type_ref.* = .{
        .name = "SerdeValue",
        .generic_args = &.{},
        .is_array = false,
        .is_nullable = false,
    };
    const params_slice = try self.allocator.alloc(ast.Param, 1);
    params_slice[0] = .{
        .name = "value",
        .type_ref = val_type_ref,
        .initializer = null,
        .is_varargs = false,
    };

    const ret_type_ref = try self.allocator.create(ast.ASTTypeRef);
    ret_type_ref.* = .{
        .name = c.name,
        .generic_args = &.{},
        .is_array = false,
        .is_nullable = false,
    };

    const value_ident = try makeIdent(self, node.line, node.column, "value");
    const raw_args = try self.allocator.alloc(*ASTNode, 1);
    raw_args[0] = value_ident;
    const raw_list_call = try makeCall(self, node.line, node.column, "asSerdeList", raw_args, &.{});

    const param_type_ref = try self.allocator.create(ast.ASTTypeRef);
    param_type_ref.* = .{
        .name = "SerdeValue",
        .generic_args = &.{},
        .is_array = false,
        .is_nullable = false,
    };
    const lambda_params = try self.allocator.alloc(ast.Param, 1);
    lambda_params[0] = .{
        .name = "v",
        .type_ref = param_type_ref,
        .initializer = null,
    };

    const v_ident = try makeIdent(self, node.line, node.column, "v");
    var map_expr: ?*ASTNode = null;
    if (is_string) {
        const as_args = try self.allocator.alloc(*ASTNode, 1);
        as_args[0] = v_ident;
        map_expr = try makeCall(self, node.line, node.column, "asString", as_args, &.{});
    } else if (is_int) {
        const as_args = try self.allocator.alloc(*ASTNode, 1);
        as_args[0] = v_ident;
        map_expr = try makeCall(self, node.line, node.column, "asInt", as_args, &.{});
    } else if (is_double) {
        const as_args = try self.allocator.alloc(*ASTNode, 1);
        as_args[0] = v_ident;
        map_expr = try makeCall(self, node.line, node.column, "asDouble", as_args, &.{});
    } else if (is_bool) {
        const as_args = try self.allocator.alloc(*ASTNode, 1);
        as_args[0] = v_ident;
        map_expr = try makeCall(self, node.line, node.column, "asBool", as_args, &.{});
    } else if (is_serializable) {
        const elem_ident = try makeIdent(self, node.line, node.column, elem_name);
        const des_item_args = try self.allocator.alloc(*ASTNode, 1);
        des_item_args[0] = v_ident;
        map_expr = try makeObjMethodCall(self, node.line, node.column, elem_ident, "deserialize", des_item_args);
    }

    const me = map_expr orelse return;
    const lambda_body = try self.allocator.alloc(*ASTNode, 1);
    lambda_body[0] = me;
    const lambda_node = try self.allocator.create(ASTNode);
    lambda_node.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .lambda_expr = .{
                .params = lambda_params,
                .body = lambda_body,
            },
        },
    };

    const des_list_args = try self.allocator.alloc(*ASTNode, 2);
    des_list_args[0] = raw_list_call;
    des_list_args[1] = lambda_node;
    const t_args = try self.allocator.alloc(*const ast.ASTTypeRef, 1);
    t_args[0] = elem_tr;
    const call_val = try makeCall(self, node.line, node.column, "deserializeList", des_list_args, t_args);

    const ret_stmt = try self.allocator.create(ASTNode);
    ret_stmt.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .return_stmt = .{
                .value = call_val,
            },
        },
    };
    const block_stmts = try self.allocator.alloc(*ASTNode, 1);
    block_stmts[0] = ret_stmt;
    const block_node = try self.allocator.create(ASTNode);
    block_node.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .block = .{
                .statements = block_stmts,
            },
        },
    };

    const des_c_name = try std.fmt.allocPrint(self.allocator, "{s}_deserialize", .{actual_c_name});
    const deserialize_fn = try self.allocator.create(ASTNode);
    deserialize_fn.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .fun_decl = .{
                .annotations = &.{},
                .modifiers = &.{},
                .name = "deserialize",
                .generic_params = &.{},
                .params = params_slice,
                .type_ref = ret_type_ref,
                .body = block_node,
                .is_expr_body = false,
                .resolved_c_name = des_c_name,
            },
        },
    };

    try emitDeserializeCompanion(self, node, c, actual_c_name, deserialize_fn);
}

fn generateSerdeDeserialize(self: *TypeChecker, node: *ASTNode, c: anytype) anyerror!void {
    if (!self.implementsContract(c.name, "Serializable")) return;
    if (c.generic_params.len > 0) return;
    const actual_c_name_early = self.alias_map.get(c.name) orelse c.name;
    if (c.is_monomorphized) {
        if (isNativeArrayBackedList(c, self)) {
            try generateSerdeListDeserialize(self, node, c, actual_c_name_early);
        }
        return;
    }
    for (c.annotations) |ann| {
        if (std.mem.eql(u8, ann.name, "Primitive")) return;
    }

    const actual_c_name = self.alias_map.get(c.name) orelse c.name;

    // Check if companion object already has deserialize
    if (self.objects_ast.get(actual_c_name)) |existing_obj| {
        for (existing_obj.data.object_decl.members) |m| {
            if (m.data == .fun_decl and std.mem.eql(u8, m.data.fun_decl.name, "deserialize")) return;
        }
    }

    // 1. Parameter `value: SerdeValue`
    const val_type_ref = try self.allocator.create(ast.ASTTypeRef);
    val_type_ref.* = .{
        .name = "SerdeValue",
        .generic_args = &.{},
        .is_array = false,
        .is_nullable = false,
    };
    const param = ast.Param{
        .name = "value",
        .type_ref = val_type_ref,
        .initializer = null,
        .is_varargs = false,
    };
    const params_slice = try self.allocator.alloc(ast.Param, 1);
    params_slice[0] = param;

    // 2. Return type: `c.name`
    const ret_type_ref = try self.allocator.create(ast.ASTTypeRef);
    ret_type_ref.* = .{
        .name = c.name,
        .generic_args = &.{},
        .is_array = false,
        .is_nullable = false,
    };

    // 3. `val obj = asSerdeObject(value)`
    const val_ident = try makeIdent(self, node.line, node.column, "value");
    const as_obj_args = try self.allocator.alloc(*ASTNode, 1);
    as_obj_args[0] = val_ident;
    const as_obj_call = try makeCall(self, node.line, node.column, "asSerdeObject", as_obj_args, &.{});

    const var_stmt = try self.allocator.create(ASTNode);
    var_stmt.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .var_decl = .{
                .is_mut = false,
                .name = "obj",
                .type_ref = null,
                .initializer = as_obj_call,
                .is_boxed = false,
                .resolved_c_name = null,
            },
        },
    };

    // 4. Constructor arguments for `c.name(arg0, arg1, ...)`
    var ctor_args = ArrayList(*ASTNode).init(self.allocator);
    defer ctor_args.deinit();
    // Presence guards for required (non-nullable, no-default) fields. They
    // run before construction so a missing key throws instead of silently
    // fabricating ""/0/empty sentinels. Unsupported kinds (Map, ...) stay
    // lenient until their deserializer lands.
    var required_checks = ArrayList(*ASTNode).init(self.allocator);
    defer required_checks.deinit();

    for (c.primary_constructor) |prop| {
        if (!prop.is_property) continue;

        const obj_ident = try makeIdent(self, node.line, node.column, "obj");
        const str_lit = try makeStringLiteral(self, node.line, node.column, serdeWireName(&prop));
        const name = prop.type_ref.name;

        if (serdePrimitiveKind(name)) |kind| {
            const call_val = try serdeDeserializePrimitive(self, node.line, node.column, obj_ident, str_lit, kind, prop.type_ref.is_nullable);
            try ctor_args.append(try serdeArgWithDefault(self, node, &prop, call_val));
            if (!prop.type_ref.is_nullable and prop.initializer == null) {
                try required_checks.append(try serdeRequireCheck(self, node, &prop, c.name));
            }
        } else if (prop.type_ref.generic_args.len == 0 and (self.implementsContract(name, "Serializable") or isSerdeUnion(self, name) or closedUnionOfRef(self, prop.type_ref) != null)) {
            // Child.deserialize(asSerdeObject(obj.get("child")))
            var companion: []const u8 = name;
            if (serdeUnionCName(self, name)) |uc| {
                try requireUnionDeserializeOrder(self, node.line, node.column, uc, name);
            } else if (closedUnionOfRef(self, prop.type_ref)) |ut| {
                const unode = try ensureAnonDeserialize(self, node, ut);
                companion = unode.data.union_decl.resolved_c_name.?;
            }
            const get_args = try self.allocator.alloc(*ASTNode, 1);
            get_args[0] = str_lit;
            const raw_field_call = try makeObjMethodCall(self, node.line, node.column, obj_ident, "get", get_args);

            const as_obj_child_args = try self.allocator.alloc(*ASTNode, 1);
            as_obj_child_args[0] = raw_field_call;
            const as_child_call = try makeCall(self, node.line, node.column, "asSerdeObject", as_obj_child_args, &.{});

            const child_ident = try makeIdent(self, node.line, node.column, companion);
            const des_args = try self.allocator.alloc(*ASTNode, 1);
            des_args[0] = as_child_call;
            const child_call = try makeObjMethodCall(self, node.line, node.column, child_ident, "deserialize", des_args);
            if (prop.type_ref.is_nullable) {
                // Absent or explicit null decodes as null, never a sentinel.
                const cond = try serdeMissingCheck(self, node, &prop);
                const null_lit = try serdeNullLiteral(self, node);
                const null_if = try self.allocator.create(ASTNode);
                null_if.* = .{
                    .line = node.line,
                    .column = node.column,
                    .resolved_type = null,
                    .expected_type = null,
                    .data = .{
                        .if_expr = .{
                            .condition = cond,
                            .then_branch = null_lit,
                            .else_branch = child_call,
                            .is_value = true,
                        },
                    },
                };
                try ctor_args.append(try serdeArgWithDefault(self, node, &prop, null_if));
            } else {
                try ctor_args.append(try serdeArgWithDefault(self, node, &prop, child_call));
                if (prop.initializer == null) {
                    try required_checks.append(try serdeRequireCheck(self, node, &prop, c.name));
                }
            }
        } else if (std.mem.eql(u8, name, "List") and prop.type_ref.generic_args.len == 1) {
            const elem_tr = prop.type_ref.generic_args[0];
            const elem_name = elem_tr.name;

            const get_args = try self.allocator.alloc(*ASTNode, 1);
            get_args[0] = str_lit;
            const raw_list_call = try makeObjMethodCall(self, node.line, node.column, obj_ident, "getList", get_args);

            const param_type_ref = try self.allocator.create(ast.ASTTypeRef);
            param_type_ref.* = .{
                .name = "SerdeValue",
                .generic_args = &.{},
                .is_array = false,
                .is_nullable = false,
            };
            const lambda_params = try self.allocator.alloc(ast.Param, 1);
            lambda_params[0] = .{
                .name = "v",
                .type_ref = param_type_ref,
                .initializer = null,
            };

            const v_ident = try makeIdent(self, node.line, node.column, "v");
            var map_expr: ?*ASTNode = null;

            if (std.mem.eql(u8, elem_name, "String")) {
                const as_args = try self.allocator.alloc(*ASTNode, 1);
                as_args[0] = v_ident;
                map_expr = try makeCall(self, node.line, node.column, "asString", as_args, &.{});
            } else if (std.mem.eql(u8, elem_name, "Int")) {
                const as_args = try self.allocator.alloc(*ASTNode, 1);
                as_args[0] = v_ident;
                map_expr = try makeCall(self, node.line, node.column, "asInt", as_args, &.{});
            } else if (std.mem.eql(u8, elem_name, "Double")) {
                const as_args = try self.allocator.alloc(*ASTNode, 1);
                as_args[0] = v_ident;
                map_expr = try makeCall(self, node.line, node.column, "asDouble", as_args, &.{});
            } else if (std.mem.eql(u8, elem_name, "Bool")) {
                const as_args = try self.allocator.alloc(*ASTNode, 1);
                as_args[0] = v_ident;
                map_expr = try makeCall(self, node.line, node.column, "asBool", as_args, &.{});
            } else if (self.implementsContract(elem_name, "Serializable") or isSerdeUnion(self, elem_name) or closedUnionOfRef(self, elem_tr) != null) {
                var companion: []const u8 = elem_name;
                if (serdeUnionCName(self, elem_name)) |uc| {
                    try requireUnionDeserializeOrder(self, node.line, node.column, uc, elem_name);
                } else if (closedUnionOfRef(self, elem_tr)) |ut| {
                    const unode = try ensureAnonDeserialize(self, node, ut);
                    companion = unode.data.union_decl.resolved_c_name.?;
                }
                const elem_ident = try makeIdent(self, node.line, node.column, companion);
                const des_item_args = try self.allocator.alloc(*ASTNode, 1);
                des_item_args[0] = v_ident;
                map_expr = try makeObjMethodCall(self, node.line, node.column, elem_ident, "deserialize", des_item_args);
            }

            if (map_expr) |me| {
                const lambda_body = try self.allocator.alloc(*ASTNode, 1);
                lambda_body[0] = me;

                const lambda_node = try self.allocator.create(ASTNode);
                lambda_node.* = .{
                    .line = node.line,
                    .column = node.column,
                    .resolved_type = null,
                    .expected_type = null,
                    .data = .{
                        .lambda_expr = .{
                            .params = lambda_params,
                            .body = lambda_body,
                        },
                    },
                };

                const des_list_args = try self.allocator.alloc(*ASTNode, 2);
                des_list_args[0] = raw_list_call;
                des_list_args[1] = lambda_node;

                const t_args = try self.allocator.alloc(*const ast.ASTTypeRef, 1);
                t_args[0] = elem_tr;

                const call_val = try makeCall(self, node.line, node.column, "deserializeList", des_list_args, t_args);
                if (prop.type_ref.is_nullable) {
                    const cond = try serdeMissingCheck(self, node, &prop);
                    const null_lit = try serdeNullLiteral(self, node);
                    const null_if = try self.allocator.create(ASTNode);
                    null_if.* = .{
                        .line = node.line,
                        .column = node.column,
                        .resolved_type = null,
                        .expected_type = null,
                        .data = .{
                            .if_expr = .{
                                .condition = cond,
                                .then_branch = null_lit,
                                .else_branch = call_val,
                                .is_value = true,
                            },
                        },
                    };
                    try ctor_args.append(try serdeArgWithDefault(self, node, &prop, null_if));
                } else {
                    try ctor_args.append(try serdeArgWithDefault(self, node, &prop, call_val));
                    if (prop.initializer == null) {
                        try required_checks.append(try serdeRequireCheck(self, node, &prop, c.name));
                    }
                }
            } else if (prop.initializer) |init_orig| {
                try ctor_args.append(try serdeCloneDefault(self, &prop, init_orig));
            } else {
                const arr_node = try self.allocator.create(ASTNode);
                arr_node.* = .{
                    .line = node.line,
                    .column = node.column,
                    .resolved_type = null,
                    .expected_type = null,
                    .data = .{
                        .array_literal = .{
                            .elements = &.{},
                        },
                    },
                };
                try ctor_args.append(arr_node);
            }
        } else if (std.mem.eql(u8, name, "Map") and prop.type_ref.generic_args.len == 2) {
            const key_tr = prop.type_ref.generic_args[0];
            const val_tr = prop.type_ref.generic_args[1];
            const val_name = val_tr.name;

            const key_ok = !key_tr.is_nullable and std.mem.eql(u8, key_tr.name, "String");
            const v_ident = try makeIdent(self, node.line, node.column, "v");
            var map_expr: ?*ASTNode = null;

            if (key_ok and !val_tr.is_nullable) {
                if (std.mem.eql(u8, val_name, "String")) {
                    const as_args = try self.allocator.alloc(*ASTNode, 1);
                    as_args[0] = v_ident;
                    map_expr = try makeCall(self, node.line, node.column, "asString", as_args, &.{});
                } else if (std.mem.eql(u8, val_name, "Int")) {
                    const as_args = try self.allocator.alloc(*ASTNode, 1);
                    as_args[0] = v_ident;
                    map_expr = try makeCall(self, node.line, node.column, "asInt", as_args, &.{});
                } else if (std.mem.eql(u8, val_name, "Double")) {
                    const as_args = try self.allocator.alloc(*ASTNode, 1);
                    as_args[0] = v_ident;
                    map_expr = try makeCall(self, node.line, node.column, "asDouble", as_args, &.{});
                } else if (std.mem.eql(u8, val_name, "Bool")) {
                    const as_args = try self.allocator.alloc(*ASTNode, 1);
                    as_args[0] = v_ident;
                    map_expr = try makeCall(self, node.line, node.column, "asBool", as_args, &.{});
                } else if (val_tr.generic_args.len == 0 and (self.implementsContract(val_name, "Serializable") or isSerdeUnion(self, val_name) or closedUnionOfRef(self, val_tr) != null)) {
                    var companion: []const u8 = val_name;
                    if (serdeUnionCName(self, val_name)) |uc| {
                        try requireUnionDeserializeOrder(self, node.line, node.column, uc, val_name);
                    } else if (closedUnionOfRef(self, val_tr)) |ut| {
                        const unode = try ensureAnonDeserialize(self, node, ut);
                        companion = unode.data.union_decl.resolved_c_name.?;
                    }
                    const map_val_ident = try makeIdent(self, node.line, node.column, companion);
                    const des_item_args = try self.allocator.alloc(*ASTNode, 1);
                    des_item_args[0] = v_ident;
                    map_expr = try makeObjMethodCall(self, node.line, node.column, map_val_ident, "deserialize", des_item_args);
                }
            }

            if (map_expr) |me| {
                const get_args = try self.allocator.alloc(*ASTNode, 1);
                get_args[0] = str_lit;
                const raw_obj_call = try makeObjMethodCall(self, node.line, node.column, obj_ident, "getObject", get_args);

                const param_type_ref = try self.allocator.create(ast.ASTTypeRef);
                param_type_ref.* = .{
                    .name = "SerdeValue",
                    .generic_args = &.{},
                    .is_array = false,
                    .is_nullable = false,
                };
                const lambda_params = try self.allocator.alloc(ast.Param, 1);
                lambda_params[0] = .{
                    .name = "v",
                    .type_ref = param_type_ref,
                    .initializer = null,
                };
                const lambda_body = try self.allocator.alloc(*ASTNode, 1);
                lambda_body[0] = me;

                const lambda_node = try self.allocator.create(ASTNode);
                lambda_node.* = .{
                    .line = node.line,
                    .column = node.column,
                    .resolved_type = null,
                    .expected_type = null,
                    .data = .{
                        .lambda_expr = .{
                            .params = lambda_params,
                            .body = lambda_body,
                        },
                    },
                };

                const des_map_args = try self.allocator.alloc(*ASTNode, 2);
                des_map_args[0] = raw_obj_call;
                des_map_args[1] = lambda_node;

                const t_args = try self.allocator.alloc(*const ast.ASTTypeRef, 1);
                t_args[0] = val_tr;

                const call_val = try makeCall(self, node.line, node.column, "deserializeStringMap", des_map_args, t_args);
                if (prop.type_ref.is_nullable) {
                    const cond = try serdeMissingCheck(self, node, &prop);
                    const null_lit = try serdeNullLiteral(self, node);
                    const null_if = try self.allocator.create(ASTNode);
                    null_if.* = .{
                        .line = node.line,
                        .column = node.column,
                        .resolved_type = null,
                        .expected_type = null,
                        .data = .{
                            .if_expr = .{
                                .condition = cond,
                                .then_branch = null_lit,
                                .else_branch = call_val,
                                .is_value = true,
                            },
                        },
                    };
                    try ctor_args.append(try serdeArgWithDefault(self, node, &prop, null_if));
                } else {
                    try ctor_args.append(try serdeArgWithDefault(self, node, &prop, call_val));
                    if (prop.initializer == null) {
                        try required_checks.append(try serdeRequireCheck(self, node, &prop, c.name));
                    }
                }
            } else if (prop.initializer) |init_orig| {
                try ctor_args.append(try serdeCloneDefault(self, &prop, init_orig));
            } else {
                const null_lit = try self.allocator.create(ASTNode);
                null_lit.* = .{
                    .line = node.line,
                    .column = node.column,
                    .resolved_type = null,
                    .expected_type = null,
                    .data = .null_literal,
                };
                try ctor_args.append(null_lit);
            }
        } else {
            if (prop.initializer) |init_orig| {
                try ctor_args.append(try serdeCloneDefault(self, &prop, init_orig));
            } else {
                const null_lit = try self.allocator.create(ASTNode);
                null_lit.* = .{
                    .line = node.line,
                    .column = node.column,
                    .resolved_type = null,
                    .expected_type = null,
                    .data = .null_literal,
                };
                try ctor_args.append(null_lit);
            }
        }
    }

    const ctor_call = try makeCall(self, node.line, node.column, c.name, try ctor_args.toOwnedSlice(), &.{});

    // 5. return ctor_call
    const ret_stmt = try self.allocator.create(ASTNode);
    ret_stmt.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .return_stmt = .{
                .value = ctor_call,
            },
        },
    };

    // 6. Block { val obj = asSerdeObject(value); <require checks>; return User(...) }
    var block_list = ArrayList(*ASTNode).init(self.allocator);
    defer block_list.deinit();
    try block_list.append(var_stmt);
    for (required_checks.items) |chk| {
        try block_list.append(chk);
    }
    try block_list.append(ret_stmt);
    const block_stmts = try block_list.toOwnedSlice();
    const block_node = try self.allocator.create(ASTNode);
    block_node.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .block = .{
                .statements = block_stmts,
            },
        },
    };

    // 7. fun_decl deserialize
    const des_c_name = try std.fmt.allocPrint(self.allocator, "{s}_deserialize", .{actual_c_name});
    const deserialize_fn = try self.allocator.create(ASTNode);
    deserialize_fn.* = .{
        .line = node.line,
        .column = node.column,
        .resolved_type = null,
        .expected_type = null,
        .data = .{
            .fun_decl = .{
                .annotations = &.{},
                .modifiers = &.{},
                .name = "deserialize",
                .generic_params = &.{},
                .params = params_slice,
                .type_ref = ret_type_ref,
                .body = block_node,
                .is_expr_body = false,
                .resolved_c_name = des_c_name,
            },
        },
    };

    try emitDeserializeCompanion(self, node, c, actual_c_name, deserialize_fn);
}

// ---------------------------------------------------------------------------
// Missing/incompatible `return` regression guard (wiring): `inferFunDecl`
// must reject block-bodied functions whose declared non-Void return type is
// not satisfied on every path. Primitive return types resolve without the
// stdlib, so these tests stay hermetic (arena-backed, no disk access).
// ---------------------------------------------------------------------------

fn inferTestFun(ret_name: ?[]const u8, body_stmts: []const *ASTNode) !void {
    const testing = std.testing;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    var checker = TypeChecker.init(arena.allocator(), "fun f(): T {\n  return 1\n}\n", "return_check_test");
    var ref_storage: ast.ASTTypeRef = undefined;
    var type_ref: ?*const ast.ASTTypeRef = null;
    if (ret_name) |rn| {
        ref_storage = .{ .name = rn, .generic_args = &[_]*const ast.ASTTypeRef{}, .is_array = false, .is_nullable = false };
        type_ref = &ref_storage;
    }
    var body: ASTNode = undefined;
    body = .{ .line = 1, .column = 1, .data = .{ .block = .{ .statements = body_stmts } } };
    var node: ASTNode = undefined;
    node = .{ .line = 1, .column = 1, .data = .{ .fun_decl = .{
        .annotations = &[_]ast.Annotation{},
        .modifiers = &[_]ast.TokenType{},
        .name = "f",
        .generic_params = &[_][]const u8{},
        .params = &[_]ast.Param{},
        .type_ref = type_ref,
        .body = &body,
        .is_expr_body = false,
        .resolved_c_name = null,
    } } };
    var out: EiwaType = undefined;
    try inferFunDecl(&checker, &node, &checker.global_scope, &out);
}

test "return check: empty body with declared return is rejected" {
    try std.testing.expectError(error.TypeError, inferTestFun("Int", &[_]*ASTNode{}));
}

test "return check: matching return type is accepted" {
    var lit_slot: ASTNode = undefined;
    var ret_slot: ASTNode = undefined;
    const stmts = [_]*ASTNode{infer_stmt_mod.mkRet(&ret_slot, infer_stmt_mod.mkIntLit(&lit_slot))};
    try inferTestFun("Int", &stmts);
}

test "return check: incompatible return type is rejected" {
    var lit_slot: ASTNode = undefined;
    var ret_slot: ASTNode = undefined;
    const stmts = [_]*ASTNode{infer_stmt_mod.mkRet(&ret_slot, infer_stmt_mod.mkIntLit(&lit_slot))};
    try std.testing.expectError(error.TypeError, inferTestFun("String", &stmts));
}

test "return check: bare return with declared return is rejected" {
    var ret_slot: ASTNode = undefined;
    const stmts = [_]*ASTNode{infer_stmt_mod.mkRet(&ret_slot, null)};
    try std.testing.expectError(error.TypeError, inferTestFun("Int", &stmts));
}

test "return check: if without else is rejected" {
    var cond_slot: ASTNode = .{ .line = 1, .column = 1, .data = .{ .bool_literal = true } };
    var lit_slot: ASTNode = undefined;
    const lit = infer_stmt_mod.mkIntLit(&lit_slot);
    var ret_slot: ASTNode = undefined;
    const ret_stmts = [_]*ASTNode{infer_stmt_mod.mkRet(&ret_slot, lit)};
    var then_slot: ASTNode = undefined;
    const then_blk = infer_stmt_mod.mkBlock(&then_slot, &ret_stmts);
    var if_slot: ASTNode = .{ .line = 1, .column = 1, .data = .{ .if_expr = .{ .condition = &cond_slot, .then_branch = then_blk, .else_branch = null } } };
    const stmts = [_]*ASTNode{&if_slot};
    try std.testing.expectError(error.TypeError, inferTestFun("Int", &stmts));
}

test "return check: if-else with both sides returning is accepted" {
    var cond_slot: ASTNode = .{ .line = 1, .column = 1, .data = .{ .bool_literal = true } };
    var lit_slot: ASTNode = undefined;
    const lit = infer_stmt_mod.mkIntLit(&lit_slot);
    var then_ret_slot: ASTNode = undefined;
    const then_ret_stmts = [_]*ASTNode{infer_stmt_mod.mkRet(&then_ret_slot, lit)};
    var then_slot: ASTNode = undefined;
    const then_blk = infer_stmt_mod.mkBlock(&then_slot, &then_ret_stmts);
    var else_ret_slot: ASTNode = undefined;
    const else_ret_stmts = [_]*ASTNode{infer_stmt_mod.mkRet(&else_ret_slot, lit)};
    var else_slot: ASTNode = undefined;
    const else_blk = infer_stmt_mod.mkBlock(&else_slot, &else_ret_stmts);
    var if_slot: ASTNode = .{ .line = 1, .column = 1, .data = .{ .if_expr = .{ .condition = &cond_slot, .then_branch = then_blk, .else_branch = else_blk } } };
    const stmts = [_]*ASTNode{&if_slot};
    try inferTestFun("Int", &stmts);
}

test "return check: Void functions keep legacy behavior" {
    // Empty Void body is fine, and a value-return in a Void body is still
    // discarded (e.g. synthetic `funPointer` trampolines wrap the lambda's
    // trailing value in a `return`).
    try inferTestFun(null, &[_]*ASTNode{});
    var lit_slot: ASTNode = undefined;
    var ret_slot: ASTNode = undefined;
    const stmts = [_]*ASTNode{infer_stmt_mod.mkRet(&ret_slot, infer_stmt_mod.mkIntLit(&lit_slot))};
    try inferTestFun(null, &stmts);
}

fn resolveTestContractArg(arg_name: []const u8, nullable: bool) !void {
    const testing = std.testing;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    var checker = TypeChecker.init(arena.allocator(), "test", "generic_arg_test");
    var cnode: ASTNode = .{ .line = 1, .column = 1, .data = .{ .contract_decl = .{
        .annotations = &[_]ast.Annotation{},
        .name = "C",
        .methods = &[_]*ASTNode{},
        .resolved_c_name = "C",
    } } };
    cnode.data.contract_decl.generic_params = &[_][]const u8{"T"};
    try checker.contracts_ast.put("C", &cnode);
    var arg_ref = ast.ASTTypeRef{ .name = arg_name, .generic_args = &[_]*const ast.ASTTypeRef{}, .is_array = false, .is_nullable = nullable };
    var base_ref = ast.ASTTypeRef{ .name = "C", .generic_args = &[_]*const ast.ASTTypeRef{&arg_ref}, .is_array = false, .is_nullable = false };
    _ = try checker.resolveTypeRef(&base_ref);
}

test "generic arg: undeclared name is rejected" {
    try std.testing.expectError(error.TypeError, resolveTestContractArg("Nope", false));
}

test "generic arg: nullable undeclared name is rejected" {
    try std.testing.expectError(error.TypeError, resolveTestContractArg("Nope", true));
}

test "generic arg: primitive, type variable and nested generics accepted" {
    // Int: primitive. T: the contract's own type variable. List<Int>: nested
    // instance validated by its own resolution (List undeclared here, so the
    // nested resolution reports the base instead — still an error, never a
    // silent pass; with List declared it resolves cleanly, see suite).
    try resolveTestContractArg("Int", false);
    try resolveTestContractArg("T", false);
    try std.testing.expectError(error.TypeError, resolveTestContractArg("List", false));
}

test "generic args: call-site check reports undeclared names" {
    const testing = std.testing;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    var checker = TypeChecker.init(arena.allocator(), "test", "generic_args_test");
    var box_node: ASTNode = .{ .line = 1, .column = 1, .data = .{ .type_decl = .{
        .annotations = &[_]ast.Annotation{},
        .name = "Box",
        .generic_params = &[_][]const u8{"T"},
        .primary_constructor = &[_]ast.ClassProp{},
        .methods = &[_]*ASTNode{},
        .resolved_c_name = "Box",
        .contracts = &[_][]const u8{},
        .skills = &[_][]const u8{},
    } } };
    try checker.classes_ast.put("Box", &box_node);
    const int_t = try arena.allocator().create(EiwaType);
    int_t.* = .Int;
    const bad_t = try arena.allocator().create(EiwaType);
    bad_t.* = .{ .Custom = "Bad" };
    const tvar_t = try arena.allocator().create(EiwaType);
    tvar_t.* = .{ .Custom = "T" };
    const ok_args = [_]*const EiwaType{int_t};
    try checker.checkGenericTypeArgs("Box", &ok_args, 1, 1);
    const tvar_args = [_]*const EiwaType{tvar_t};
    try checker.checkGenericTypeArgs("Box", &tvar_args, 1, 1);
    const bad_args = [_]*const EiwaType{bad_t};
    try testing.expectError(error.TypeError, checker.checkGenericTypeArgs("Box", &bad_args, 1, 1));
    // Unknown base defers to downstream "not found" errors: silent here.
    try checker.checkGenericTypeArgs("Missing", &bad_args, 1, 1);
}
