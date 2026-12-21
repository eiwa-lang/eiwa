const std = @import("std");
const compat = @import("compat.zig");
const ArrayList = compat.ArrayList;

pub const EiwaType = union(enum) {
    Int,
    Double,
    String,
    Bool,
    Pointer: *const EiwaType,
    Void,
    Null,
    Unknown,
    Array: *const EiwaType,
    Custom: []const u8,
    Function: struct {
        params: []const *const EiwaType,
        return_type: *const EiwaType,
        c_name: []const u8,
        receiver: ?*const EiwaType = null,
    },
    Union: struct {
        left: *const EiwaType,
        right: *const EiwaType,
    },
    GenericParam: []const u8,
    GenericInstance: struct {
        base_name: []const u8,
        type_args: []const *const EiwaType,
    },

    /// Strip snake_case module prefix for display (`a_b_Foo` → `Foo`).
    pub fn shortName(name: []const u8) []const u8 {
        var i: usize = 0;
        while (i < name.len) {
            var j = i;
            while (j < name.len and name[j] != '_') : (j += 1) {}
            if (j > i and name[i] >= 'A' and name[i] <= 'Z') return name[i..];
            if (j >= name.len) break;
            i = j + 1;
        }
        return name;
    }

    /// Pretty-printer (`Persona?`, `String | Int`). Note: Zig 0.16 only
    /// dispatches to it via the `{f}` specifier, not `{}` (which dumps).
    pub fn format(self: EiwaType, writer: anytype) !void {
        switch (self) {
            .Int => try writer.writeAll("Int"),
            .Double => try writer.writeAll("Double"),
            .String => try writer.writeAll("String"),
            .Bool => try writer.writeAll("Bool"),
            .Pointer => |elem| {
                if (elem.* == .Void) {
                    try writer.writeAll("Pointer");
                } else {
                    try writer.writeAll("Pointer<");
                    try elem.format(writer);
                    try writer.writeAll(">");
                }
            },
            .Void => try writer.writeAll("Void"),
            .Null => try writer.writeAll("null"),
            .Unknown => try writer.writeAll("Unknown"),
            .Array => |elem| {
                try writer.writeAll("NativeArray<");
                try elem.format(writer);
                try writer.writeAll(">");
            },
            .Custom => |name| try writer.writeAll(shortName(name)),
            .Function => |f| {
                if (f.receiver) |r| {
                    try r.format(writer);
                    try writer.writeAll(".(");
                } else {
                    try writer.writeAll("fun(");
                }
                for (f.params, 0..) |p, i| {
                    if (i > 0) try writer.writeAll(", ");
                    try p.format(writer);
                }
                try writer.writeAll("): ");
                try f.return_type.format(writer);
            },
            .Union => |u| {
                if (u.right.* == .Null) {
                    try u.left.format(writer);
                    try writer.writeAll("?");
                } else {
                    try u.left.format(writer);
                    try writer.writeAll(" | ");
                    try u.right.format(writer);
                }
            },
            .GenericParam => |name| try writer.writeAll(name),
            .GenericInstance => |g| {
                try writer.writeAll(shortName(g.base_name));
                try writer.writeAll("<");
                for (g.type_args, 0..) |arg, i| {
                    if (i > 0) try writer.writeAll(", ");
                    try arg.format(writer);
                }
                try writer.writeAll(">");
            },
        }
    }

    pub fn formatTypeName(self: EiwaType, buf: []u8) []const u8 {
        var w = FixedWriter{ .buffer = buf, .pos = 0 };
        self.format(&w) catch return "Unknown";
        return buf[0..w.pos];
    }

    const FixedWriter = struct {
        buffer: []u8,
        pos: usize = 0,

        pub fn writeAll(self: *FixedWriter, bytes: []const u8) !void {
            if (self.pos >= self.buffer.len) return;
            const remaining = self.buffer.len - self.pos;
            const to_copy = @min(remaining, bytes.len);
            @memcpy(self.buffer[self.pos .. self.pos + to_copy], bytes[0..to_copy]);
            self.pos += to_copy;
        }
    };

    pub fn formatSafe(self: EiwaType, writer: anytype) !void {
        switch (self) {
            .Int => try writer.writeAll("Int"),
            .Double => try writer.writeAll("Double"),
            .String => try writer.writeAll("String"),
            .Bool => try writer.writeAll("Bool"),
            .Pointer => |elem| {
                if (elem.* == .Void) {
                    try writer.writeAll("Pointer");
                } else {
                    try writer.writeAll("Pointer_");
                    try elem.formatSafe(writer);
                }
            },
            .Void => try writer.writeAll("Void"),
            .Null => try writer.writeAll("Null"),
            .Unknown => try writer.writeAll("Unknown"),
            .Array => |elem| {
                try writer.writeAll("Array_");
                try elem.formatSafe(writer);
            },
            .Custom => |name| {
                if (std.mem.indexOf(u8, name, " | ") != null) {
                    var it = std.mem.splitSequence(u8, name, " | ");
                    var idx: usize = 0;
                    while (it.next()) |part| : (idx += 1) {
                        if (idx > 0) try writer.writeAll("_or_");
                        for (part) |c| {
                            if (c == '<' or c == '>' or c == ',' or c == '|') {
                                try writer.writeAll("_");
                            } else if (c == ' ' or c == '?') {
                                // skip
                            } else {
                                var buf: [1]u8 = .{c};
                                try writer.writeAll(&buf);
                            }
                        }
                    }
                } else {
                    for (name) |c| {
                        if (c == '<' or c == '>' or c == ',' or c == '|') {
                            try writer.writeAll("_");
                        } else if (c == ' ' or c == '?') {
                            // skip
                        } else {
                            var buf: [1]u8 = .{c};
                            try writer.writeAll(&buf);
                        }
                    }
                }
            },
            .Function => |f| {
                if (f.receiver) |r| {
                    try r.formatSafe(writer);
                    try writer.writeAll("_");
                }
                try writer.writeAll("fun_");
                for (f.params, 0..) |p, i| {
                    if (i > 0) try writer.writeAll("_");
                    try p.formatSafe(writer);
                }
                try writer.writeAll("_ret_");
                try f.return_type.formatSafe(writer);
            },
            .Union => |u| {
                if (u.right.* == .Null) {
                    try u.left.formatSafe(writer);
                    try writer.writeAll("Opt");
                } else {
                    try u.left.formatSafe(writer);
                    try writer.writeAll("_or_");
                    try u.right.formatSafe(writer);
                }
            },
            .GenericParam => |name| try writer.writeAll(name),
            .GenericInstance => |g| {
                try writer.writeAll(g.base_name);
                try writer.writeAll("_");
                for (g.type_args, 0..) |arg, i| {
                    if (i > 0) try writer.writeAll("_");
                    try arg.formatSafe(writer);
                }
            },
        }
    }
};

const ast = @import("ast.zig");

pub const VariableSymbol = struct {
    eiwa_type: *const EiwaType,
    is_mut: bool,
    is_boxed: bool = false,
    decl_node: ?*ast.ASTNode = null,
    is_narrowed: bool = false,
};

pub const Symbol = struct {
    variable: ?VariableSymbol = null,
    overloads: ?ArrayList(*const EiwaType) = null,

    pub fn isVariable(self: Symbol) bool {
        return self.variable != null;
    }

    pub fn isOverloads(self: Symbol) bool {
        return self.overloads != null;
    }
};

pub const Scope = struct {
    allocator: std.mem.Allocator,
    parent: ?*Scope,
    symbols: std.StringHashMap(*Symbol),
    is_function_boundary: bool = false,
    is_lambda_boundary: bool = false,
    is_receiver_boundary: bool = false,
    is_loop_boundary: bool = false,

    pub fn init(allocator: std.mem.Allocator, parent: ?*Scope) Scope {
        return Scope{
            .allocator = allocator,
            .parent = parent,
            .symbols = std.StringHashMap(*Symbol).init(allocator),
            .is_function_boundary = false,
            .is_lambda_boundary = false,
            .is_loop_boundary = false,
        };
    }

    pub fn deinit(self: *Scope) void {
        self.symbols.deinit();
    }

    pub fn define(self: *Scope, name: []const u8, t: *const EiwaType, is_mut: bool, is_func: bool) !void {
        if (self.symbols.getPtr(name)) |sym_ptr| {
            var sym = sym_ptr.*;

            if (is_func) {
                if (sym.overloads) |overloads| {
                    for (overloads.items) |ov| {
                        if (isCompatible(ov, t)) return;
                    }
                    try (&sym.overloads.?).append(t);
                    return;
                }
                var list = ArrayList(*const EiwaType).init(self.allocator);
                try list.append(t);
                sym.overloads = list;
            } else {
                if (sym.variable) |existing| {
                    if (isCompatible(existing.eiwa_type, t)) return;
                }
                sym.variable = .{ .eiwa_type = t, .is_mut = is_mut };
            }
            sym_ptr.* = sym;
        } else {
            const new_sym = try self.allocator.create(Symbol);
            try self.symbols.put(name, new_sym);
            var sym = Symbol{};
            if (is_func) {
                var list = ArrayList(*const EiwaType).init(self.allocator);
                try list.append(t);
                sym.overloads = list;
            } else {
                sym.variable = .{ .eiwa_type = t, .is_mut = is_mut };
            }
            new_sym.* = sym;
        }
    }

    pub fn lookupVariableSymbol(self: *Scope, name: []const u8) ?*const VariableSymbol {
        if (self.symbols.getPtr(name)) |sym_ptr| {
            if (sym_ptr.*.variable) |_| return &sym_ptr.*.variable.?;
        }
        if (self.parent) |p| {
            return p.lookupVariableSymbol(name);
        }
        return null;
    }

    pub fn lookupVariable(self: *Scope, name: []const u8) ?*const EiwaType {
        if (self.symbols.getPtr(name)) |sym_ptr| {
            if (sym_ptr.*.variable) |v| return v.eiwa_type;
        }
        if (self.parent) |p| {
            return p.lookupVariable(name);
        }
        return null;
    }

    pub fn lookupFunctions(self: *Scope, name: []const u8) ?[]const *const EiwaType {
        if (self.symbols.getPtr(name)) |sym_ptr| {
            if (sym_ptr.*.overloads) |overloads| return overloads.items;
        }
        if (self.parent) |p| {
            return p.lookupFunctions(name);
        }
        return null;
    }
};

pub fn isNullable(t: *const EiwaType) bool {
    return switch (t.*) {
        .Null => true,
        .Pointer => true,
        .Union => |u| isNullable(u.left) or isNullable(u.right),
        else => false,
    };
}

/// True for `Int?` / `Bool?` / `Double?` — a union whose only non-null
/// variant is a primitive scalar: these are heap-boxed so zero stays distinct from null).
pub fn isNullableScalar(t: *const EiwaType) bool {
    if (!isNullable(t)) return false;
    const base = extractBaseType(t);
    return switch (base.*) {
        .Int, .Bool, .Double => true,
        else => false,
    };
}

/// True for the raw (non-nullable) primitive scalars.
pub fn isRawScalar(t: *const EiwaType) bool {
    return switch (t.*) {
        .Int, .Bool, .Double => true,
        else => false,
    };
}

pub fn extractBaseType(t: *const EiwaType) *const EiwaType {
    return switch (t.*) {
        .Union => |u| if (u.right.* == .Null) extractBaseType(u.left) else t,
        else => t,
    };
}

/// Scalar kind allowed as a typed enum value (`enum E: T`).
pub const EnumScalarKind = enum { int, double, bool, string };

pub fn enumScalarKind(t: EiwaType) ?EnumScalarKind {
    const base = extractBaseType(&t).*;
    return switch (base) {
        .Int => .int,
        .Double => .double,
        .Bool => .bool,
        .String => .string,
        .Custom => |n| blk: {
            const short = EiwaType.shortName(n);
            if (std.mem.eql(u8, short, "Int")) break :blk .int;
            if (std.mem.eql(u8, short, "Double")) break :blk .double;
            if (std.mem.eql(u8, short, "Bool")) break :blk .bool;
            if (std.mem.eql(u8, short, "String")) break :blk .string;
            break :blk null;
        },
        else => null,
    };
}

/// Project `Union(T, Null)` to `T`.
pub fn stripNull(t: *const EiwaType) *const EiwaType {
    return switch (t.*) {
        .Union => |u| {
            if (u.right.* == .Null) return stripNull(u.left);
            if (u.left.* == .Null) return stripNull(u.right);
            return t;
        },
        else => t,
    };
}

pub fn isBool(t: *const EiwaType) bool {
    const base = extractBaseType(t);
    switch (base.*) {
        .Bool => return true,
        .Custom => |name| {
            return std.mem.eql(u8, name, "Bool") or std.mem.eql(u8, name, "core_Bool");
        },
        else => return false,
    }
}

pub fn isCompatible(expected: *const EiwaType, actual: *const EiwaType) bool {
    if (expected.* == .Unknown or actual.* == .Unknown) return true;
    if (isNullable(expected) and actual.* == .Null) return true;
    if (isNullable(actual) and !isNullable(expected)) return false;
    if (expected.* == .Pointer and actual.* == .Union and isNullable(actual)) return false;

    const exp_base = extractBaseType(expected);
    const act_base = extractBaseType(actual);

    if (std.meta.activeTag(exp_base.*) == std.meta.activeTag(act_base.*)) {
        switch (exp_base.*) {
            .Custom => |name| {
                if (act_base.* == .Custom) {
                    return std.mem.eql(u8, name, act_base.Custom);
                }
                return false;
            },
            .Array => |elem| {
                if (act_base.* == .Array) {
                    return isCompatible(elem, act_base.Array);
                }
                return false;
            },
            .Pointer => |elem| {
                if (std.meta.activeTag(act_base.*) == .Pointer) {
                    if (elem.* == .Void or act_base.Pointer.* == .Void) return true;
                    return isCompatible(elem, act_base.Pointer);
                }
                return false;
            },
            .Function => |f_exp| {
                if (act_base.* != .Function) return false;
                const f_act = act_base.Function;
                if (f_exp.params.len != f_act.params.len) return false;
                if (f_exp.receiver) |rec_exp| {
                    if (f_act.receiver) |rec_act| {
                        if (!isCompatible(rec_exp, rec_act)) return false;
                    } else {
                        return false;
                    }
                } else {
                    if (f_act.receiver != null) return false;
                }
                for (f_exp.params, 0..) |p_exp, i| {
                    if (!isCompatible(p_exp, f_act.params[i])) return false;
                }
return isCompatible(f_exp.return_type, f_act.return_type);
            },
            else => return true,
        }
    }
    return false;
}

test "explicitly nullable pointer requires narrowing before a plain Pointer" {
    var void_t: EiwaType = .Void;
    const ptr_t = EiwaType{ .Pointer = &void_t };
    var null_t: EiwaType = .Null;
    const nullable_ptr = EiwaType{ .Union = .{ .left = &ptr_t, .right = &null_t } };
    try std.testing.expect(!isCompatible(&ptr_t, &nullable_ptr));
    try std.testing.expect(isCompatible(&nullable_ptr, &ptr_t));
}

test "shortName strips snake_case module prefixes" {
    try std.testing.expectEqualStrings("PersonaResponse", EiwaType.shortName("persona_dtos_PersonaResponse"));
    try std.testing.expectEqualStrings("String", EiwaType.shortName("core_String"));
    try std.testing.expectEqualStrings("Foo_Bar", EiwaType.shortName("m_Foo_Bar"));
    try std.testing.expectEqualStrings("Persona", EiwaType.shortName("Persona"));
    try std.testing.expectEqualStrings("foo_bar", EiwaType.shortName("foo_bar"));
}
