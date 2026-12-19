const std = @import("std");
const ast = @import("../../core/ast.zig");
const compat = @import("../../core/compat.zig");
const types_mapping = @import("types.zig");
const eiwa_types = @import("../../core/type_system.zig");
const expression = @import("expression.zig");
const core = @import("core.zig");
const c_bindings = @import("c_bindings.zig");
const llvm = c_bindings.llvm;

/// Exit blocks of the loops enclosing the code under emission, so `break`
/// knows where to jump. Keyed by LLVM function: lambda bodies emit into
/// their own function value, so a break inside a lambda never resolves an
/// outer loop (that would be a cross-function branch = invalid IR).
/// Single-threaded emission; push/pop always paired via `defer`.
const LoopFrame = struct {
    func: llvm.LLVMValueRef,
    after_bb: llvm.LLVMBasicBlockRef,
    /// Phase 76: when set, the loop collects iteration values into the
    /// buffer at `buf_addr` (an alloca holding the raw NativeArray pointer).
    collect: ?ForCollect = null,
};

/// Collection state for a value-positioned `for`.
pub const ForCollect = struct {
    buf_addr: llvm.LLVMValueRef,
    elem_type: llvm.LLVMTypeRef,
    elem_stride: i64,
    /// True when iteration values are nullable (`T?`): nulls are skipped.
    nullable: bool,
    /// The body's trailing value node, evaluated once per iteration.
    trailing: *ast.ASTNode,
};

const LoopStack = struct {
    inline_frames: [8]LoopFrame = undefined,
    inline_len: usize = 0,
    spilled: std.ArrayListUnmanaged(LoopFrame) = .empty,

    fn push(self: *LoopStack, func: llvm.LLVMValueRef, after_bb: llvm.LLVMBasicBlockRef, collect: ?ForCollect) anyerror!void {
        const frame = LoopFrame{ .func = func, .after_bb = after_bb, .collect = collect };
        if (self.inline_len < self.inline_frames.len) {
            self.inline_frames[self.inline_len] = frame;
            self.inline_len += 1;
            return;
        }
        try self.spilled.append(std.heap.page_allocator, frame);
    }

    fn pop(self: *LoopStack) void {
        if (self.spilled.items.len > 0) {
            _ = self.spilled.pop();
            return;
        }
        if (self.inline_len > 0) self.inline_len -= 1;
    }

    fn innermostFor(self: *LoopStack, func: llvm.LLVMValueRef) ?LoopFrame {
        var i = self.spilled.items.len;
        while (i > 0) {
            i -= 1;
            if (self.spilled.items[i].func == func) return self.spilled.items[i];
        }
        var j = self.inline_len;
        while (j > 0) {
            j -= 1;
            if (self.inline_frames[j].func == func) return self.inline_frames[j];
        }
        return null;
    }

    fn countFor(self: *LoopStack, func: llvm.LLVMValueRef) usize {
        return countFuncMatches(self.spilled.items, func) +
            countFuncMatches(self.inline_frames[0..self.inline_len], func);
    }
};

threadlocal var loop_stack = LoopStack{};

fn countFuncMatches(entries: anytype, func: llvm.LLVMValueRef) usize {
    var n: usize = 0;
    for (entries) |e| {
        if (e.func == func) n += 1;
    }
    return n;
}

const TryEntry = struct {
    func: llvm.LLVMValueRef,
    loop_depth: usize,
};

const TryStack = struct {
    inline_entries: [8]TryEntry = undefined,
    inline_len: usize = 0,
    spilled: std.ArrayListUnmanaged(TryEntry) = .empty,

    fn push(self: *TryStack, func: llvm.LLVMValueRef) anyerror!void {
        const entry = TryEntry{ .func = func, .loop_depth = loop_stack.countFor(func) };
        if (self.inline_len < self.inline_entries.len) {
            self.inline_entries[self.inline_len] = entry;
            self.inline_len += 1;
            return;
        }
        try self.spilled.append(std.heap.page_allocator, entry);
    }

    fn popFor(self: *TryStack, func: llvm.LLVMValueRef) void {
        var i = self.spilled.items.len;
        while (i > 0) {
            i -= 1;
            if (self.spilled.items[i].func == func) {
                _ = self.spilled.orderedRemove(i);
                return;
            }
        }
        var j = self.inline_len;
        while (j > 0) {
            j -= 1;
            if (self.inline_entries[j].func == func) {
                var k = j;
                while (k + 1 < self.inline_len) : (k += 1) {
                    self.inline_entries[k] = self.inline_entries[k + 1];
                }
                self.inline_len -= 1;
                return;
            }
        }
    }

    fn countFor(self: *TryStack, func: llvm.LLVMValueRef) usize {
        return countFuncMatches(self.spilled.items, func) +
            countFuncMatches(self.inline_entries[0..self.inline_len], func);
    }

    fn countAfter(self: *TryStack, func: llvm.LLVMValueRef, depth: usize) usize {
        var n: usize = 0;
        for (self.spilled.items) |e| {
            if (e.func == func and e.loop_depth >= depth) n += 1;
        }
        var j: usize = 0;
        while (j < self.inline_len) : (j += 1) {
            if (self.inline_entries[j].func == func and self.inline_entries[j].loop_depth >= depth) n += 1;
        }
        return n;
    }
};

threadlocal var try_stack = TryStack{};

pub fn tryPush(func: llvm.LLVMValueRef) anyerror!void {
    try try_stack.push(func);
}

pub fn tryPopFor(func: llvm.LLVMValueRef) void {
    try_stack.popFor(func);
}

fn emitPops(
    ctx: llvm.LLVMContextRef,
    mod: llvm.LLVMModuleRef,
    builder: llvm.LLVMBuilderRef,
    n: usize,
) anyerror!void {
    var i: usize = 0;
    while (i < n) : (i += 1) {
        try emitTryPop(ctx, mod, builder);
    }
}

fn emitReturnPops(
    ctx: llvm.LLVMContextRef,
    mod: llvm.LLVMModuleRef,
    builder: llvm.LLVMBuilderRef,
    func_val: llvm.LLVMValueRef,
) anyerror!void {
    try emitPops(ctx, mod, builder, try_stack.countFor(func_val));
}

// Same leak as return, for `leave` targeting a loop outside open trys.
// A try opened inside the target loop body sees it open (depth recorded at
// push >= current depth); older ones survive. Bookkeeping untouched: the
// branch diverges, surviving paths still see them.
fn emitLeavePops(
    ctx: llvm.LLVMContextRef,
    mod: llvm.LLVMModuleRef,
    builder: llvm.LLVMBuilderRef,
    func_val: llvm.LLVMValueRef,
) anyerror!void {
    const depth = loop_stack.countFor(func_val);
    try emitPops(ctx, mod, builder, try_stack.countAfter(func_val, depth));
}

fn excFunc(mod: llvm.LLVMModuleRef, ctx: llvm.LLVMContextRef, name: []const u8, takes_arg: bool) !llvm.LLVMValueRef {
    const name_z = try std.heap.page_allocator.dupeZ(u8, name);
    defer std.heap.page_allocator.free(name_z);
    if (llvm.LLVMGetNamedFunction(mod, name_z.ptr)) |f| return f;
    const ptr_type = llvm.LLVMPointerTypeInContext(ctx, 0);
    const ft = if (takes_arg) blk: {
        var ps = [_]llvm.LLVMTypeRef{ptr_type};
        break :blk llvm.LLVMFunctionType(llvm.LLVMVoidTypeInContext(ctx), &ps, 1, 0);
    } else blk: {
        var ps = [_]llvm.LLVMTypeRef{};
        break :blk llvm.LLVMFunctionType(ptr_type, &ps, 0, 0);
    };
    return llvm.LLVMAddFunction(mod, name_z.ptr, ft);
}

pub fn excGet(ctx: llvm.LLVMContextRef, mod: llvm.LLVMModuleRef, builder: llvm.LLVMBuilderRef, name: []const u8) !llvm.LLVMValueRef {
    const f = try excFunc(mod, ctx, name, false);
    const ft = llvm.LLVMGlobalGetValueType(f);
    return llvm.LLVMBuildCall2(builder, ft, f, null, 0, "exc_get");
}

pub fn excSet(ctx: llvm.LLVMContextRef, mod: llvm.LLVMModuleRef, builder: llvm.LLVMBuilderRef, name: []const u8, arg: llvm.LLVMValueRef) !void {
    const f = try excFunc(mod, ctx, name, true);
    const ft = llvm.LLVMGlobalGetValueType(f);
    var args = [_]llvm.LLVMValueRef{arg};
    _ = llvm.LLVMBuildCall2(builder, ft, f, &args, 1, "");
}

/// Shared lowering for `return v` and lambda-local `break v`.
fn emitReturnValue(
    ctx: llvm.LLVMContextRef,
    mod: llvm.LLVMModuleRef,
    builder: llvm.LLVMBuilderRef,
    func_val: llvm.LLVMValueRef,
    scope: *std.StringHashMap(llvm.LLVMValueRef),
    structs: *std.StringHashMap(core.StructInfo),
    libs: *const std.StringHashMap(std.StringHashMap([]const u8)),
    val_node: *ast.ASTNode,
    declared_ret: ?*const eiwa_types.EiwaType,
) anyerror!void {
    var ret_val = try expression.emitExpression(ctx, mod, builder, scope, structs, libs, val_node);
    const fn_type = llvm.LLVMGlobalGetValueType(func_val);
    const expected_ret_type = llvm.LLVMGetReturnType(fn_type);

    const fat_type = types_mapping.getFatPointerType(ctx);
    if (expected_ret_type == fat_type and llvm.LLVMTypeOf(ret_val) != fat_type) {
        // The target contract is the function's declared return
        // type (deterministic vtable lookup); an empty name would
        // make findVtableGlobal scan every vtable and attach a
        // random one (e.g. `return this` in start(): Awaitable<T>
        // picked `collections_MutableList_Int_Serializable_vtable`
        // because the short-name derivation ended in `Int`).
        var contract_c_name: []const u8 = "";
        if (declared_ret) |drt| {
            contract_c_name = switch (eiwa_types.extractBaseType(drt).*) {
                .Custom => |n| n,
                .GenericInstance => |gi| gi.base_name,
                else => "",
            };
        }
        var union_ret = false;
        if (declared_ret) |drt| {
            union_ret = types_mapping.isRegisteredUnion(drt.*, expression.global_unions_ast_ptr);
        }
        if (val_node.resolved_type) |val_rt| {
            if (expression.concreteCNameForVtable(val_rt)) |val_c_name| {
                if (union_ret) {
                    ret_val = expression.coerceToUnion(ctx, mod, builder, ret_val, val_c_name) catch ret_val;
                } else {
                    ret_val = expression.coerceToContract(ctx, mod, builder, ret_val, val_c_name, contract_c_name) catch ret_val;
                }
            }
        }
    }
    // Coerce the return value to the function's declared return type.
    if (llvm.LLVMGetTypeKind(expected_ret_type) == llvm.LLVMVoidTypeKind) {
        try emitReturnPops(ctx, mod, builder, func_val);
        _ = llvm.LLVMBuildRetVoid(builder);
    } else {
        if (declared_ret) |drt| {
            ret_val = expression.coerceToNullableScalar(ctx, mod, builder, ret_val, drt);
            ret_val = expression.coerceCollectionArg(builder, structs, ret_val, val_node.resolved_type, drt);
        }
        if (llvm.LLVMTypeOf(ret_val) != expected_ret_type) {
            ret_val = expression.coerceArg(builder, ret_val, expected_ret_type);
        }
        try emitReturnPops(ctx, mod, builder, func_val);
        _ = llvm.LLVMBuildRet(builder, ret_val);
    }
}

/// Shared lowering for `throw E`. Terminates the current block via longjmp/unwind branches 
/// and leaves the builder in a fresh dead block, so callers must NOT emit a second terminator.
fn emitThrowStmt(
    ctx: llvm.LLVMContextRef,
    mod: llvm.LLVMModuleRef,
    builder: llvm.LLVMBuilderRef,
    func_val: llvm.LLVMValueRef,
    scope: *std.StringHashMap(llvm.LLVMValueRef),
    structs: *std.StringHashMap(core.StructInfo),
    libs: *const std.StringHashMap(std.StringHashMap([]const u8)),
    throw_node: *ast.ASTNode,
) anyerror!void {
    const th = throw_node.data.throw_stmt;
    const throw_ptr_type = llvm.LLVMPointerTypeInContext(ctx, 0);
    const throw_i32_type = llvm.LLVMInt32TypeInContext(ctx);

    const throw_exc_val = try expression.emitExpression(ctx, mod, builder, scope, structs, libs, th.expr);
    const throw_fat_type = types_mapping.getFatPointerType(ctx);
    var throw_fat_exc = throw_exc_val;
    if (llvm.LLVMTypeOf(throw_exc_val) != throw_fat_type) {
        var throw_conc_c: []const u8 = "";
        if (th.expr.resolved_type) |rt| {
            throw_conc_c = switch (rt.*) {
                .Custom => |n| n,
                .GenericInstance => |gi| gi.base_name,
                else => "",
            };
        }
        // Pure ControlFlow exceptions carry the ControlFlow vtable.
        var throw_contract_c: []const u8 = "Throwable";
        if (throw_conc_c.len > 0) {
            const has_ctrl_vt = try expression.findVtableGlobal(ctx, mod, throw_conc_c, "ControlFlow");
            if (has_ctrl_vt != null) {
                const has_throw_vt = try expression.findVtableGlobal(ctx, mod, throw_conc_c, "Throwable");
                if (has_throw_vt == null) throw_contract_c = "ControlFlow";
            }
        }
        throw_fat_exc = expression.coerceToContract(ctx, mod, builder, throw_exc_val, throw_conc_c, throw_contract_c) catch blk: {
            var f = llvm.LLVMConstNull(throw_fat_type);
            f = llvm.LLVMBuildInsertValue(builder, f, throw_exc_val, 0, "fat_data");
            break :blk f;
        };
    }
    const throw_data = llvm.LLVMBuildExtractValue(builder, throw_fat_exc, 0, "throw_data");
    const throw_table = llvm.LLVMBuildExtractValue(builder, throw_fat_exc, 1, "throw_table");
    try excSet(ctx, mod, builder, "eiwa_exc_active_data_set", throw_data);
    try excSet(ctx, mod, builder, "eiwa_exc_active_table_set", throw_table);

    const throw_cur_stack = try excGet(ctx, mod, builder, "eiwa_exc_top_get");
    const throw_null_ptr = llvm.LLVMConstNull(throw_ptr_type);
    const throw_has_handler = llvm.LLVMBuildICmp(builder, llvm.LLVMIntNE, throw_cur_stack, throw_null_ptr, "has_handler");

    const throw_do_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "throw.do");
    const throw_unhandled_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "throw.unhandled");
    _ = llvm.LLVMBuildCondBr(builder, throw_has_handler, throw_do_bb, throw_unhandled_bb);

    llvm.LLVMPositionBuilderAtEnd(builder, throw_do_bb);
    {
        const frame_type = llvm.LLVMGetTypeByName(mod, "EiwaExceptionFrame") orelse return error.ExceptionRuntimeMissing;
        const buf_gep = llvm.LLVMBuildStructGEP2(builder, frame_type, throw_cur_stack, 0, "stack_buf");
        const buf_ptr = llvm.LLVMBuildBitCast(builder, buf_gep, throw_ptr_type, "sbuf");
        const longjmp_func = (llvm.LLVMGetNamedFunction(mod, "_longjmp") orelse llvm.LLVMGetNamedFunction(mod, "longjmp")) orelse return error.ExceptionRuntimeMissing;
        const lj_type = llvm.LLVMGlobalGetValueType(longjmp_func);
        const one_i32 = llvm.LLVMConstInt(throw_i32_type, 1, 0);
        var lj_args = [_]llvm.LLVMValueRef{ buf_ptr, one_i32 };
        _ = llvm.LLVMBuildCall2(builder, lj_type, longjmp_func, &lj_args, 2, "");
        _ = llvm.LLVMBuildUnreachable(builder);
    }

    llvm.LLVMPositionBuilderAtEnd(builder, throw_unhandled_bb);
    try emitUnhandledReport(ctx, mod, builder, func_val, "unhandled exception (no active handler)");

    // throw never falls through: both branches end in unreachable. Put
    // the builder in a fresh unreachable block so subsequent statements
    // (if any) still have a valid (dead) insertion point without
    // leaving an unterminated basic block in the module.
    const throw_cont_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "throw.cont");
    llvm.LLVMPositionBuilderAtEnd(builder, throw_cont_bb);
    _ = llvm.LLVMBuildUnreachable(builder);
    const throw_dead_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "throw.dead");
    llvm.LLVMPositionBuilderAtEnd(builder, throw_dead_bb);
}

fn sameVtableValue(a: llvm.LLVMValueRef, b: llvm.LLVMValueRef) bool {
    const ia = llvm.LLVMGetInitializer(a) orelse return false;
    const ib = llvm.LLVMGetInitializer(b) orelse return false;
    const ta = llvm.LLVMTypeOf(ia);
    if (llvm.LLVMGetTypeKind(ta) != llvm.LLVMStructTypeKind) return false;
    const tb = llvm.LLVMTypeOf(ib);
    if (llvm.LLVMGetTypeKind(tb) != llvm.LLVMStructTypeKind) return false;
    const n = llvm.LLVMCountStructElementTypes(ta);
    if (n != llvm.LLVMCountStructElementTypes(tb)) return false;
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        if (llvm.LLVMGetOperand(ia, i) != llvm.LLVMGetOperand(ib, i)) return false;
    }
    return true;
}

fn unhandledDisplayName(mod: llvm.LLVMModuleRef, full: []const u8) []const u8 {
    var n = full;
    if (std.mem.endsWith(u8, n, "_vtable")) n = n[0 .. n.len - "_vtable".len];
    var contract: []const u8 = "";
    for ([_][]const u8{ "_Throwable", "_ControlFlow" }) |s| {
        if (std.mem.endsWith(u8, n, s)) {
            contract = s[1..];
            n = n[0 .. n.len - s.len];
            break;
        }
    }
    if (contract.len == 0) return "Throwable";
    const full_z = std.heap.page_allocator.dupeZ(u8, full) catch return n;
    defer std.heap.page_allocator.free(full_z);
    const mg = llvm.LLVMGetNamedGlobal(mod, full_z.ptr) orelse return n;
    var best = n;
    var rest = n;
    while (std.mem.indexOfScalar(u8, rest, '_')) |idx| {
        rest = rest[idx + 1 ..];
        const cand = std.fmt.allocPrint(std.heap.page_allocator, "{s}_{s}_vtable", .{ rest, contract }) catch continue;
        defer std.heap.page_allocator.free(cand);
        const cand_z = std.heap.page_allocator.dupeZ(u8, cand) catch continue;
        defer std.heap.page_allocator.free(cand_z);
        if (llvm.LLVMGetNamedGlobal(mod, cand_z.ptr)) |cg| {
            if (sameVtableValue(mg, cg)) best = rest;
        }
    }
    if (best.len == 0) return "Throwable";
    return best;
}

fn libc_fn(
    mod: llvm.LLVMModuleRef,
    name: [*:0]const u8,
    ret: llvm.LLVMTypeRef,
    params: []llvm.LLVMTypeRef,
    varargs: bool,
) struct { fn_val: llvm.LLVMValueRef, fn_type: llvm.LLVMTypeRef } {
    const f = llvm.LLVMGetNamedFunction(mod, name) orelse
        llvm.LLVMAddFunction(mod, name, llvm.LLVMFunctionType(ret, params.ptr, @intCast(params.len), if (varargs) 1 else 0));
    return .{ .fn_val = f, .fn_type = llvm.LLVMGlobalGetValueType(f) };
}

fn emitUnhandledReport(
    ctx: llvm.LLVMContextRef,
    mod: llvm.LLVMModuleRef,
    builder: llvm.LLVMBuilderRef,
    func_val: llvm.LLVMValueRef,
    static_msg: [*:0]const u8,
) anyerror!void {
    const ptr_type = llvm.LLVMPointerTypeInContext(ctx, 0);
    const i32_type = llvm.LLVMInt32TypeInContext(ctx);
    const i64_type = llvm.LLVMInt64TypeInContext(ctx);

    const data = try excGet(ctx, mod, builder, "eiwa_exc_active_data_get");
    const table = try excGet(ctx, mod, builder, "eiwa_exc_active_table_get");
    const null_ptr = llvm.LLVMConstNull(ptr_type);
    try excSet(ctx, mod, builder, "eiwa_exc_active_data_set", null_ptr);
    try excSet(ctx, mod, builder, "eiwa_exc_active_table_set", null_ptr);

    const report_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "unhandled.report");
    const fallback_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "unhandled.fallback");

    var fdopen_ps = [_]llvm.LLVMTypeRef{ i32_type, ptr_type };
    const fdopen_lib = libc_fn(mod, "fdopen", ptr_type, &fdopen_ps, false);
    const wmode = llvm.LLVMBuildGlobalStringPtr(builder, "w", "unhandled_wmode");
    var fdargs = [_]llvm.LLVMValueRef{ llvm.LLVMConstInt(i32_type, 2, 0), wmode };
    const err = llvm.LLVMBuildCall2(builder, fdopen_lib.fn_type, fdopen_lib.fn_val, &fdargs, 2, "unhandled_stderr");
    var fprintf_ps = [_]llvm.LLVMTypeRef{ ptr_type, ptr_type };
    const fprintf_lib = libc_fn(mod, "fprintf", i32_type, &fprintf_ps, true);
    const fprintf_fn = fprintf_lib.fn_val;
    const fprintf_ft = fprintf_lib.fn_type;
    var getenv_ps = [_]llvm.LLVMTypeRef{ptr_type};
    const getenv_lib = libc_fn(mod, "getenv", ptr_type, &getenv_ps, false);
    const getenv_fn = getenv_lib.fn_val;
    const getenv_ft = getenv_lib.fn_type;
    var strcmp_ps = [_]llvm.LLVMTypeRef{ ptr_type, ptr_type };
    const strcmp_lib = libc_fn(mod, "strcmp", i32_type, &strcmp_ps, false);
    const strcmp_fn = strcmp_lib.fn_val;
    const strcmp_ft = strcmp_lib.fn_type;
    var isatty_ps = [_]llvm.LLVMTypeRef{i32_type};
    const isatty_lib = libc_fn(mod, "isatty", i32_type, &isatty_ps, false);
    const isatty_fn = isatty_lib.fn_val;
    const isatty_ft = isatty_lib.fn_type;

    const nc_name = llvm.LLVMBuildGlobalStringPtr(builder, "NO_COLOR", "unhandled_nc");
    var nc_args = [_]llvm.LLVMValueRef{nc_name};
    const nc_ptr = llvm.LLVMBuildCall2(builder, getenv_ft, getenv_fn, &nc_args, 1, "unhandled_nc_ptr");
    const has_nc = llvm.LLVMBuildICmp(builder, llvm.LLVMIntNE, nc_ptr, null_ptr, "unhandled_has_nc");
    const term_name = llvm.LLVMBuildGlobalStringPtr(builder, "TERM", "unhandled_term");
    var term_args = [_]llvm.LLVMValueRef{term_name};
    const term_ptr = llvm.LLVMBuildCall2(builder, getenv_ft, getenv_fn, &term_args, 1, "unhandled_term_ptr");
    const term_null = llvm.LLVMBuildIsNull(builder, term_ptr, "unhandled_term_null");
    const empty_str = llvm.LLVMBuildGlobalStringPtr(builder, "", "unhandled_empty");
    const safe_term = llvm.LLVMBuildSelect(builder, term_null, empty_str, term_ptr, "unhandled_safe_term");
    const dumb_lit = llvm.LLVMBuildGlobalStringPtr(builder, "dumb", "unhandled_dumb");
    var cmp_args = [_]llvm.LLVMValueRef{ safe_term, dumb_lit };
    const cmp_res = llvm.LLVMBuildCall2(builder, strcmp_ft, strcmp_fn, &cmp_args, 2, "unhandled_cmp");
    const is_dumb_eq = llvm.LLVMBuildICmp(builder, llvm.LLVMIntEQ, cmp_res, llvm.LLVMConstInt(i32_type, 0, 0), "unhandled_dumb_eq");
    const term_set = llvm.LLVMBuildNot(builder, term_null, "unhandled_term_set");
    const is_dumb = llvm.LLVMBuildAnd(builder, term_set, is_dumb_eq, "unhandled_is_dumb");
    var tty_args = [_]llvm.LLVMValueRef{llvm.LLVMConstInt(i32_type, 2, 0)};
    const tty_res = llvm.LLVMBuildCall2(builder, isatty_ft, isatty_fn, &tty_args, 1, "unhandled_tty");
    const is_tty = llvm.LLVMBuildICmp(builder, llvm.LLVMIntNE, tty_res, llvm.LLVMConstInt(i32_type, 0, 0), "unhandled_is_tty");
    const no_nc = llvm.LLVMBuildNot(builder, has_nc, "unhandled_no_nc");
    const no_dumb = llvm.LLVMBuildNot(builder, is_dumb, "unhandled_no_dumb");
    const colors_ok = llvm.LLVMBuildAnd(builder, no_nc, no_dumb, "unhandled_colors_ok");
    const colors = llvm.LLVMBuildAnd(builder, colors_ok, is_tty, "unhandled_colors");

    const c_red_c = llvm.LLVMBuildGlobalStringPtr(builder, "\x1b[1;31m", "unhandled_c_red");
    const c_bold_c = llvm.LLVMBuildGlobalStringPtr(builder, "\x1b[1m", "unhandled_c_bold");
    const c_cyan_c = llvm.LLVMBuildGlobalStringPtr(builder, "\x1b[36m", "unhandled_c_cyan");
    const c_rst_c = llvm.LLVMBuildGlobalStringPtr(builder, "\x1b[0m", "unhandled_c_rst");
    const c_empty = llvm.LLVMBuildGlobalStringPtr(builder, "", "unhandled_c_empty");
    const c_red = llvm.LLVMBuildSelect(builder, colors, c_red_c, c_empty, "unhandled_red");
    const c_bold = llvm.LLVMBuildSelect(builder, colors, c_bold_c, c_empty, "unhandled_bold");
    const c_cyan = llvm.LLVMBuildSelect(builder, colors, c_cyan_c, c_empty, "unhandled_cyan");
    const c_rst = llvm.LLVMBuildSelect(builder, colors, c_rst_c, c_empty, "unhandled_rst");
    const fmt1 = llvm.LLVMBuildGlobalStringPtr(builder, "%serror:%s %sunhandled %s: %s%s\n", "unhandled_fmt1");
    const fmt1d = llvm.LLVMBuildGlobalStringPtr(builder, "%serror:%s %s%s\n", "unhandled_fmt1d");
    const hintfmt = llvm.LLVMBuildGlobalStringPtr(builder, "  %s-->%s throw reached the top level without a matching try/catch\n", "unhandled_hintfmt");

    const guard_z = try std.heap.page_allocator.dupeZ(u8, "eiwa_unhandled_active");
    defer std.heap.page_allocator.free(guard_z);
    const guard = llvm.LLVMGetNamedGlobal(mod, guard_z.ptr) orelse blk: {
        const g = llvm.LLVMAddGlobal(mod, i32_type, guard_z.ptr);
        llvm.LLVMSetInitializer(g, llvm.LLVMConstInt(i32_type, 0, 0));
        llvm.LLVMSetLinkage(g, llvm.LLVMCommonLinkage);
        break :blk g;
    };
    const guard_val = llvm.LLVMBuildLoad2(builder, i32_type, guard, "unhandled_active");
    const reentered = llvm.LLVMBuildICmp(builder, llvm.LLVMIntNE, guard_val, llvm.LLVMConstInt(i32_type, 0, 0), "unhandled_reentry");
    const no_data = llvm.LLVMBuildIsNull(builder, data, "unhandled_no_data");
    const no_table = llvm.LLVMBuildIsNull(builder, table, "unhandled_no_table");
    const no_exc = llvm.LLVMBuildOr(builder, no_data, no_table, "unhandled_no_exc");
    const use_fallback = llvm.LLVMBuildOr(builder, reentered, no_exc, "unhandled_use_fallback");
    _ = llvm.LLVMBuildCondBr(builder, use_fallback, fallback_bb, report_bb);

    llvm.LLVMPositionBuilderAtEnd(builder, fallback_bb);
    {
        const detail = llvm.LLVMBuildGlobalStringPtr(builder, static_msg, "unhandled_detail");
        var fargs = [_]llvm.LLVMValueRef{ err, fmt1d, c_red, c_rst, c_bold, detail, c_rst };
        _ = llvm.LLVMBuildCall2(builder, fprintf_ft, fprintf_fn, &fargs, 7, "");
        var hargs = [_]llvm.LLVMValueRef{ err, hintfmt, c_cyan, c_rst };
        _ = llvm.LLVMBuildCall2(builder, fprintf_ft, fprintf_fn, &hargs, 4, "");
        const exit_func = llvm.LLVMGetNamedFunction(mod, "exit") orelse return error.ExceptionRuntimeMissing;
        const exit_type = llvm.LLVMGlobalGetValueType(exit_func);
        var exit_args = [_]llvm.LLVMValueRef{llvm.LLVMConstInt(i32_type, 1, 0)};
        _ = llvm.LLVMBuildCall2(builder, exit_type, exit_func, &exit_args, 1, "");
        _ = llvm.LLVMBuildUnreachable(builder);
    }

    llvm.LLVMPositionBuilderAtEnd(builder, report_bb);
    _ = llvm.LLVMBuildStore(builder, llvm.LLVMConstInt(i32_type, 1, 0), guard);

    var vt_names = compat.ArrayList([]const u8).init(std.heap.page_allocator);
    defer vt_names.deinit();
    var vt_it = llvm.LLVMGetFirstGlobal(mod);
    while (vt_it) |g| : (vt_it = llvm.LLVMGetNextGlobal(g)) {
        const g_name = std.mem.span(llvm.LLVMGetValueName(g));
        if (std.mem.endsWith(u8, g_name, "_Throwable_vtable") or std.mem.endsWith(u8, g_name, "_ControlFlow_vtable")) {
            vt_names.append(g_name) catch continue;
        }
    }

    var type_val = llvm.LLVMBuildGlobalStringPtr(builder, "Throwable", "unhandled_type_dflt");
    for (vt_names.items) |g_name| {
        const g_z = std.heap.page_allocator.dupeZ(u8, g_name) catch continue;
        defer std.heap.page_allocator.free(g_z);
        const g = llvm.LLVMGetNamedGlobal(mod, g_z.ptr) orelse continue;
        const disp = unhandledDisplayName(mod, g_name);
        const disp_z = std.heap.page_allocator.dupeZ(u8, disp) catch continue;
        defer std.heap.page_allocator.free(disp_z);
        const name_str = llvm.LLVMBuildGlobalStringPtr(builder, disp_z.ptr, "unhandled_type");
        const is_match = llvm.LLVMBuildICmp(builder, llvm.LLVMIntEQ, table, g, "unhandled_type_eq");
        type_val = llvm.LLVMBuildSelect(builder, is_match, name_str, type_val, "unhandled_type_sel");
    }

    const stub_z = try std.heap.page_allocator.dupeZ(u8, "eiwa_unhandled_nomsg");
    defer std.heap.page_allocator.free(stub_z);
    const stub = llvm.LLVMGetNamedFunction(mod, stub_z.ptr) orelse blk: {
        var sps = [_]llvm.LLVMTypeRef{ptr_type};
        const sft = llvm.LLVMFunctionType(ptr_type, &sps, 1, 0);
        const f = llvm.LLVMAddFunction(mod, stub_z.ptr, sft);
        llvm.LLVMSetLinkage(f, llvm.LLVMInternalLinkage);
        const ebb = llvm.LLVMAppendBasicBlockInContext(ctx, f, "entry");
        const tb = llvm.LLVMCreateBuilderInContext(ctx);
        llvm.LLVMPositionBuilderAtEnd(tb, ebb);
        _ = llvm.LLVMBuildRet(tb, llvm.LLVMConstNull(ptr_type));
        llvm.LLVMDisposeBuilder(tb);
        break :blk f;
    };
    const stub_ptr = llvm.LLVMBuildPointerCast(builder, stub, ptr_type, "unhandled_stub");
    var vidx = [_]llvm.LLVMValueRef{llvm.LLVMConstInt(i64_type, 0, 0)};
    const slot_ptr = llvm.LLVMBuildGEP2(builder, ptr_type, table, &vidx, 1, "unhandled_slot");
    const fn_ptr = llvm.LLVMBuildLoad2(builder, ptr_type, slot_ptr, "unhandled_fn");
    const fn_null = llvm.LLVMBuildIsNull(builder, fn_ptr, "unhandled_fn_null");
    const safe_fn = llvm.LLVMBuildSelect(builder, fn_null, stub_ptr, fn_ptr, "unhandled_fn_sel");
    var mps = [_]llvm.LLVMTypeRef{ptr_type};
    const msg_ft = llvm.LLVMFunctionType(ptr_type, &mps, 1, 0);
    var margs = [_]llvm.LLVMValueRef{data};
    const msg_obj = llvm.LLVMBuildCall2(builder, msg_ft, safe_fn, &margs, 1, "unhandled_msg_obj");

    const fallback_chars = llvm.LLVMBuildGlobalStringPtr(builder, "<no message>", "unhandled_no_msg");
    const msgok_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "unhandled.msgok");
    const msgfb_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "unhandled.msgfb");
    const print_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "unhandled.print");
    const msg_null = llvm.LLVMBuildIsNull(builder, msg_obj, "unhandled_msg_null");
    _ = llvm.LLVMBuildCondBr(builder, msg_null, msgfb_bb, msgok_bb);

    llvm.LLVMPositionBuilderAtEnd(builder, msgok_bb);
    const field0 = llvm.LLVMBuildLoad2(builder, ptr_type, msg_obj, "unhandled_field0");
    const chars_null = llvm.LLVMBuildIsNull(builder, field0, "unhandled_chars_null");
    const ok_chars = llvm.LLVMBuildSelect(builder, chars_null, fallback_chars, field0, "unhandled_chars_sel");
    _ = llvm.LLVMBuildBr(builder, print_bb);

    llvm.LLVMPositionBuilderAtEnd(builder, msgfb_bb);
    _ = llvm.LLVMBuildBr(builder, print_bb);

    llvm.LLVMPositionBuilderAtEnd(builder, print_bb);
    const msg_chars = llvm.LLVMBuildPhi(builder, ptr_type, "unhandled_chars");
    var phi_vals = [_]llvm.LLVMValueRef{ fallback_chars, ok_chars };
    var phi_bbs = [_]llvm.LLVMBasicBlockRef{ msgfb_bb, msgok_bb };
    llvm.LLVMAddIncoming(msg_chars, &phi_vals, &phi_bbs, 2);

    var pargs = [_]llvm.LLVMValueRef{ err, fmt1, c_red, c_rst, c_bold, type_val, msg_chars, c_rst };
    _ = llvm.LLVMBuildCall2(builder, fprintf_ft, fprintf_fn, &pargs, 8, "");
    var hargs = [_]llvm.LLVMValueRef{ err, hintfmt, c_cyan, c_rst };
    _ = llvm.LLVMBuildCall2(builder, fprintf_ft, fprintf_fn, &hargs, 4, "");
    const exit_func = llvm.LLVMGetNamedFunction(mod, "exit") orelse return error.ExceptionRuntimeMissing;
    const exit_type = llvm.LLVMGlobalGetValueType(exit_func);
    var exit_args = [_]llvm.LLVMValueRef{llvm.LLVMConstInt(i32_type, 1, 0)};
    _ = llvm.LLVMBuildCall2(builder, exit_type, exit_func, &exit_args, 1, "");
    _ = llvm.LLVMBuildUnreachable(builder);
}

/// `Throwable` vtable, else the `ControlFlow` one. Null when neither exists.
fn findExceptionVtable(ctx: llvm.LLVMContextRef, mod: llvm.LLVMModuleRef, concrete_c_name: []const u8) anyerror!llvm.LLVMValueRef {
    if (try expression.findVtableGlobal(ctx, mod, concrete_c_name, "Throwable")) |vt| return vt;
    if (try expression.findVtableGlobal(ctx, mod, concrete_c_name, "ControlFlow")) |vt| return vt;
    return null;
}

fn checkVtableMatch(ctx: llvm.LLVMContextRef, mod: llvm.LLVMModuleRef, builder: llvm.LLVMBuilderRef, ptr_type: llvm.LLVMTypeRef, exc_vtable: llvm.LLVMValueRef, tr_rt: eiwa_types.EiwaType) anyerror!llvm.LLVMValueRef {
    var is_m = llvm.LLVMConstInt(llvm.LLVMInt1TypeInContext(ctx), 0, 0);
    const base_rt = eiwa_types.extractBaseType(&tr_rt);
    if (types_mapping.isContractType(base_rt.*, expression.global_contracts_ast_ptr)) {
        return llvm.LLVMConstInt(llvm.LLVMInt1TypeInContext(ctx), 1, 0);
    }
    switch (base_rt.*) {
        .Custom => |n| {
            if (try findExceptionVtable(ctx, mod, n)) |target_vt| {
                const vt_cast = llvm.LLVMBuildPointerCast(builder, target_vt, ptr_type, "target_vt_cast");
                const matches_type = llvm.LLVMBuildICmp(builder, llvm.LLVMIntEQ, exc_vtable, vt_cast, "matches_type");
                is_m = llvm.LLVMBuildOr(builder, is_m, matches_type, "is_m_or");
            }
        },
        .GenericInstance => |gi| {
            if (try findExceptionVtable(ctx, mod, gi.base_name)) |target_vt| {
                const vt_cast = llvm.LLVMBuildPointerCast(builder, target_vt, ptr_type, "target_vt_cast");
                const matches_type = llvm.LLVMBuildICmp(builder, llvm.LLVMIntEQ, exc_vtable, vt_cast, "matches_type");
                is_m = llvm.LLVMBuildOr(builder, is_m, matches_type, "is_m_or");
            }
        },
        .Union => |u| {
            const sub_m1 = try checkVtableMatch(ctx, mod, builder, ptr_type, exc_vtable, u.left.*);
            const sub_m2 = try checkVtableMatch(ctx, mod, builder, ptr_type, exc_vtable, u.right.*);
            const sub_m = llvm.LLVMBuildOr(builder, sub_m1, sub_m2, "is_m_or_union");
            is_m = llvm.LLVMBuildOr(builder, is_m, sub_m, "is_m_or");
        },
        else => {
            is_m = llvm.LLVMConstInt(llvm.LLVMInt1TypeInContext(ctx), 1, 0);
        },
    }
    return is_m;
}

/// Rethrows to the next handler (aborts when unhandled).
fn emitRethrowException(
    ctx: llvm.LLVMContextRef,
    mod: llvm.LLVMModuleRef,
    builder: llvm.LLVMBuilderRef,
    func_val: llvm.LLVMValueRef,
    exc_val: llvm.LLVMValueRef,
) anyerror!void {
    const ptr_type = llvm.LLVMPointerTypeInContext(ctx, 0);
    const i32_type = llvm.LLVMInt32TypeInContext(ctx);
    const re_data = llvm.LLVMBuildExtractValue(builder, exc_val, 0, "re_data");
    const re_table = llvm.LLVMBuildExtractValue(builder, exc_val, 1, "re_table");
    try excSet(ctx, mod, builder, "eiwa_exc_active_data_set", re_data);
    try excSet(ctx, mod, builder, "eiwa_exc_active_table_set", re_table);
    const cur_stack2 = try excGet(ctx, mod, builder, "eiwa_exc_top_get");
    const null_ptr2 = llvm.LLVMConstNull(ptr_type);
    const has_handler2 = llvm.LLVMBuildICmp(builder, llvm.LLVMIntNE, cur_stack2, null_ptr2, "has_handler2");

    const rethrow_do_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "rethrow.do");
    const rethrow_unhandled_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "rethrow.unhandled");
    _ = llvm.LLVMBuildCondBr(builder, has_handler2, rethrow_do_bb, rethrow_unhandled_bb);

    llvm.LLVMPositionBuilderAtEnd(builder, rethrow_do_bb);
    {
        const frame_type = llvm.LLVMGetTypeByName(mod, "EiwaExceptionFrame") orelse return error.ExceptionRuntimeMissing;
        const buf_gep2 = llvm.LLVMBuildStructGEP2(builder, frame_type, cur_stack2, 0, "stack_buf2");
        const buf_ptr2 = llvm.LLVMBuildBitCast(builder, buf_gep2, ptr_type, "sbuf2");
        const longjmp_func2 = (llvm.LLVMGetNamedFunction(mod, "_longjmp") orelse llvm.LLVMGetNamedFunction(mod, "longjmp")) orelse return error.ExceptionRuntimeMissing;
        const lj_type2 = llvm.LLVMGlobalGetValueType(longjmp_func2);
        const one_i322 = llvm.LLVMConstInt(i32_type, 1, 0);
        var lj_args2 = [_]llvm.LLVMValueRef{ buf_ptr2, one_i322 };
        _ = llvm.LLVMBuildCall2(builder, lj_type2, longjmp_func2, &lj_args2, 2, "");
        _ = llvm.LLVMBuildUnreachable(builder);
    }

    llvm.LLVMPositionBuilderAtEnd(builder, rethrow_unhandled_bb);
    try emitUnhandledReport(ctx, mod, builder, func_val, "unhandled exception (no matching handler)");
}

/// { wants_control, wants_normal } per catch-list type. Unions OR arms.
fn catchTypeKind(ctx: llvm.LLVMContextRef, mod: llvm.LLVMModuleRef, tr: *const ast.ASTTypeRef) anyerror![2]bool {
    if (tr.resolved_type) |rt| {
        return typeWantsKind(ctx, mod, rt);
    }
    if (std.mem.endsWith(u8, tr.name, "ControlFlow")) return .{ true, false };
    if (try expression.findVtableGlobal(ctx, mod, tr.name, "ControlFlow")) |_| return .{ true, false };
    return .{ false, true };
}

fn typeWantsKind(ctx: llvm.LLVMContextRef, mod: llvm.LLVMModuleRef, rt: *const eiwa_types.EiwaType) anyerror![2]bool {
    const base_rt = eiwa_types.extractBaseType(rt);
    switch (base_rt.*) {
        .Custom => |n| {
            if (std.mem.endsWith(u8, n, "ControlFlow")) return .{ true, false };
            if (try expression.findVtableGlobal(ctx, mod, n, "ControlFlow")) |_| return .{ true, false };
            return .{ false, true };
        },
        .GenericInstance => |gi| {
            if (std.mem.endsWith(u8, gi.base_name, "ControlFlow")) return .{ true, false };
            if (try expression.findVtableGlobal(ctx, mod, gi.base_name, "ControlFlow")) |_| return .{ true, false };
            return .{ false, true };
        },
        .Union => |u| {
            const l = try typeWantsKind(ctx, mod, u.left);
            const r = try typeWantsKind(ctx, mod, u.right);
            return .{ l[0] or r[0], l[1] or r[1] };
        },
        else => return .{ false, true },
    }
}

pub fn allocInEntryBlock(
    ctx: llvm.LLVMContextRef,
    builder: llvm.LLVMBuilderRef,
    ty: llvm.LLVMTypeRef,
    name: [*:0]const u8,
) llvm.LLVMValueRef {
    const cur_bb = llvm.LLVMGetInsertBlock(builder);
    if (cur_bb == null) {
        return llvm.LLVMBuildAlloca(builder, ty, name);
    }
    const func_val = llvm.LLVMGetBasicBlockParent(cur_bb);
    if (func_val == null) {
        return llvm.LLVMBuildAlloca(builder, ty, name);
    }
    const entry_bb = llvm.LLVMGetEntryBasicBlock(func_val);
    const tmp = llvm.LLVMCreateBuilderInContext(ctx);
    defer llvm.LLVMDisposeBuilder(tmp);
    if (llvm.LLVMGetFirstInstruction(entry_bb)) |first| {
        llvm.LLVMPositionBuilderBefore(tmp, first);
    } else {
        llvm.LLVMPositionBuilderAtEnd(tmp, entry_bb);
    }
    return llvm.LLVMBuildAlloca(tmp, ty, name);
}

/// Shared `setjmp`/`longjmp` exception frame for `try` (statement and value
/// emitters). Pushes the frame, emits the `setjmp` dispatch and leaves the
/// builder positioned at the `try` body block.
pub const TryFrame = struct {
    try_bb: llvm.LLVMBasicBlockRef,
    catch_bb: llvm.LLVMBasicBlockRef,
    after_bb: llvm.LLVMBasicBlockRef,
};

pub fn emitTryBegin(
    ctx: llvm.LLVMContextRef,
    mod: llvm.LLVMModuleRef,
    builder: llvm.LLVMBuilderRef,
    func_val: llvm.LLVMValueRef,
) !TryFrame {
    const ptr_type = llvm.LLVMPointerTypeInContext(ctx, 0);
    const i32_type = llvm.LLVMInt32TypeInContext(ctx);
    const frame_type = llvm.LLVMGetTypeByName(mod, "EiwaExceptionFrame") orelse return error.ExceptionRuntimeMissing;

    const frame_ptr = allocInEntryBlock(ctx, builder, frame_type, "exc_frame");
    llvm.LLVMSetAlignment(frame_ptr, 16);

    const cur_stack = try excGet(ctx, mod, builder, "eiwa_exc_top_get");
    const next_gep = llvm.LLVMBuildStructGEP2(builder, frame_type, frame_ptr, 1, "frame_next");
    _ = llvm.LLVMBuildStore(builder, cur_stack, next_gep);
    try excSet(ctx, mod, builder, "eiwa_exc_top_set", frame_ptr);

    const buf_gep = llvm.LLVMBuildStructGEP2(builder, frame_type, frame_ptr, 0, "frame_buf");
    const buf_ptr = llvm.LLVMBuildBitCast(builder, buf_gep, ptr_type, "fbuf");
    const setjmp_func = (llvm.LLVMGetNamedFunction(mod, "_setjmp") orelse llvm.LLVMGetNamedFunction(mod, "setjmp")) orelse return error.ExceptionRuntimeMissing;
    const sj_type = llvm.LLVMGlobalGetValueType(setjmp_func);
    var sj_args = [_]llvm.LLVMValueRef{buf_ptr};
    const sj_ret = llvm.LLVMBuildCall2(builder, sj_type, setjmp_func, &sj_args, 1, "setjmp_ret");
    const zero_i32 = llvm.LLVMConstInt(i32_type, 0, 0);
    const is_try = llvm.LLVMBuildICmp(builder, llvm.LLVMIntEQ, sj_ret, zero_i32, "is_try");

    const try_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "try.body");
    const catch_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "try.catch");
    const after_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "try.after");
    _ = llvm.LLVMBuildCondBr(builder, is_try, try_bb, catch_bb);

    llvm.LLVMPositionBuilderAtEnd(builder, try_bb);
    return .{ .try_bb = try_bb, .catch_bb = catch_bb, .after_bb = after_bb };
}

/// Pops the exception frame. Shared by the success-path fallthrough and the
/// catch entry (both must unwind before branching on).
pub fn emitTryPop(
    ctx: llvm.LLVMContextRef,
    mod: llvm.LLVMModuleRef,
    builder: llvm.LLVMBuilderRef,
) !void {
    const ptr_type = llvm.LLVMPointerTypeInContext(ctx, 0);
    const frame_type = llvm.LLVMGetTypeByName(mod, "EiwaExceptionFrame") orelse return error.ExceptionRuntimeMissing;
    const stack = try excGet(ctx, mod, builder, "eiwa_exc_top_get");
    const next_gep = llvm.LLVMBuildStructGEP2(builder, frame_type, stack, 1, "next_pop");
    const next_val = llvm.LLVMBuildLoad2(builder, ptr_type, next_gep, "next_val_pop");
    try excSet(ctx, mod, builder, "eiwa_exc_top_set", next_val);
}

/// Result slot for value `try/catch`: catch bodies store here.
pub const TryCatchRes = struct {
    ptr: llvm.LLVMValueRef,
    expected: ?*const eiwa_types.EiwaType,
};

/// Shared catch dispatch for statement (`res = null`) and value `try/catch`.
/// Ends positioned at `frame.after_bb`.
pub fn emitTryCatches(
    ctx: llvm.LLVMContextRef,
    mod: llvm.LLVMModuleRef,
    builder: llvm.LLVMBuilderRef,
    func_val: llvm.LLVMValueRef,
    scope: *std.StringHashMap(llvm.LLVMValueRef),
    structs: *std.StringHashMap(core.StructInfo),
    libs: *const std.StringHashMap(std.StringHashMap([]const u8)),
    catches: []const ast.CatchBlock,
    frame: TryFrame,
    res: ?TryCatchRes,
    declared_ret: ?*const eiwa_types.EiwaType,
) !void {
    llvm.LLVMPositionBuilderAtEnd(builder, frame.catch_bb);
    try emitTryPop(ctx, mod, builder);
    // Catch-entry pop unwinds one frame at runtime; mirror it in the
    // return-path bookkeeping (catch bodies see one fewer open frame, and
    // the join stays balanced: push(+1) + catch-entry(-1) == 0 net).
    try_stack.popFor(func_val);
    const ptr_type = llvm.LLVMPointerTypeInContext(ctx, 0);
    const fat_type = types_mapping.getFatPointerType(ctx);
    const exc_data = try excGet(ctx, mod, builder, "eiwa_exc_active_data_get");
    const exc_table = try excGet(ctx, mod, builder, "eiwa_exc_active_table_get");
    var exc_val = llvm.LLVMConstNull(fat_type);
    exc_val = llvm.LLVMBuildInsertValue(builder, exc_val, exc_data, 0, "exc_data");
    exc_val = llvm.LLVMBuildInsertValue(builder, exc_val, exc_table, 1, "exc_table");
    try excSet(ctx, mod, builder, "eiwa_exc_active_data_set", llvm.LLVMConstNull(ptr_type));
    try excSet(ctx, mod, builder, "eiwa_exc_active_table_set", llvm.LLVMConstNull(ptr_type));

    // ControlFlow bypass: generic handlers never observe control-flow
    // exceptions, only explicit ControlFlow catches do.
    const exc_vtable_all = llvm.LLVMBuildExtractValue(builder, exc_val, 1, "exc_vtable_all");
    const i1_type = llvm.LLVMInt1TypeInContext(ctx);
    var is_ctrl = llvm.LLVMConstInt(i1_type, 0, 0);
    var vt_it = llvm.LLVMGetFirstGlobal(mod);
    while (vt_it) |g| : (vt_it = llvm.LLVMGetNextGlobal(g)) {
        const g_name = std.mem.span(llvm.LLVMGetValueName(g));
        if (std.mem.endsWith(u8, g_name, "_ControlFlow_vtable")) {
            const vt_cast = llvm.LLVMBuildPointerCast(builder, g, ptr_type, "ctrl_vt_cast");
            const vt_eq = llvm.LLVMBuildICmp(builder, llvm.LLVMIntEQ, exc_vtable_all, vt_cast, "is_ctrl_eq");
            is_ctrl = llvm.LLVMBuildOr(builder, is_ctrl, vt_eq, "is_ctrl_or");
        }
    }

    if (catches.len > 0) {
        const rethrow_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "catch.rethrow");
        var cur_check_bb = frame.catch_bb;

        for (catches, 0..) |c, idx| {
            llvm.LLVMPositionBuilderAtEnd(builder, cur_check_bb);

            const catch_body_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "catch.body");
            const is_last_catch = (idx + 1 == catches.len);
            const next_check_bb = if (!is_last_catch)
                llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "catch.check")
            else
                rethrow_bb;

            // take = matched AND kind-agrees.
            var is_matched = llvm.LLVMConstInt(i1_type, 1, 0);
            var wants_ctrl = false;
            var wants_normal = false;
            if (c.types.len > 0) {
                const exc_vtable = exc_vtable_all;
                is_matched = llvm.LLVMConstInt(i1_type, 0, 0);
                for (c.types) |tr| {
                    const kind = try catchTypeKind(ctx, mod, tr);
                    if (kind[0]) wants_ctrl = true;
                    if (kind[1]) wants_normal = true;
                    if (tr.resolved_type) |rt| {
                        const sub_m = try checkVtableMatch(ctx, mod, builder, ptr_type, exc_vtable, rt.*);
                        is_matched = llvm.LLVMBuildOr(builder, is_matched, sub_m, "is_matched_or");
                    } else {
                        if (try findExceptionVtable(ctx, mod, tr.name)) |target_vt| {
                            const vt_cast = llvm.LLVMBuildPointerCast(builder, target_vt, ptr_type, "target_vt_cast");
                            const matches_type = llvm.LLVMBuildICmp(builder, llvm.LLVMIntEQ, exc_vtable, vt_cast, "matches_type");
                            is_matched = llvm.LLVMBuildOr(builder, is_matched, matches_type, "is_matched_or");
                        } else {
                            is_matched = llvm.LLVMConstInt(i1_type, 1, 0);
                        }
                    }
                }
            } else {
                wants_normal = true;
            }
            const wants_ctrl_v = llvm.LLVMConstInt(i1_type, if (wants_ctrl) 1 else 0, 0);
            const wants_normal_v = llvm.LLVMConstInt(i1_type, if (wants_normal) 1 else 0, 0);
            const take_ctrl = llvm.LLVMBuildAnd(builder, is_ctrl, wants_ctrl_v, "take_ctrl");
            const not_ctrl = llvm.LLVMBuildNot(builder, is_ctrl, "not_ctrl");
            const take_normal = llvm.LLVMBuildAnd(builder, not_ctrl, wants_normal_v, "take_normal");
            const kind_ok = llvm.LLVMBuildOr(builder, take_ctrl, take_normal, "kind_ok");
            const take = llvm.LLVMBuildAnd(builder, is_matched, kind_ok, "take_catch");
            _ = llvm.LLVMBuildCondBr(builder, take, catch_body_bb, next_check_bb);

            // --- Catch Body ---
            llvm.LLVMPositionBuilderAtEnd(builder, catch_body_bb);
            if (c.var_name) |var_name| {
                const v_z = try std.heap.page_allocator.dupeZ(u8, var_name);
                defer std.heap.page_allocator.free(v_z);

                const var_alloca = allocInEntryBlock(ctx, builder, fat_type, v_z.ptr);
                _ = llvm.LLVMBuildStore(builder, exc_val, var_alloca);
                try scope.put(var_name, var_alloca);
            }
            if (res) |r| {
                try expression.emitBlockOrExpr(ctx, mod, builder, func_val, scope, structs, libs, c.body, r.ptr, r.expected);
            } else {
                try emitStatement(ctx, mod, builder, func_val, scope, structs, libs, c.body, declared_ret);
            }
            if (llvm.LLVMGetBasicBlockTerminator(llvm.LLVMGetInsertBlock(builder)) == null) {
                _ = llvm.LLVMBuildBr(builder, frame.after_bb);
            }

            cur_check_bb = next_check_bb;
        }

        // --- Rethrow Block ---
        llvm.LLVMPositionBuilderAtEnd(builder, rethrow_bb);
        try emitRethrowException(ctx, mod, builder, func_val, exc_val);
    } else {
        // Bare `try {}` swallows normal exceptions; ControlFlow propagates.
        llvm.LLVMPositionBuilderAtEnd(builder, frame.catch_bb);
        const swallow_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "try.swallow");
        const propagate_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "try.propagate");
        _ = llvm.LLVMBuildCondBr(builder, is_ctrl, propagate_bb, swallow_bb);
        llvm.LLVMPositionBuilderAtEnd(builder, swallow_bb);
        const ptr_null = llvm.LLVMConstNull(llvm.LLVMPointerTypeInContext(ctx, 0));
        try excSet(ctx, mod, builder, "eiwa_exc_active_data_set", ptr_null);
        try excSet(ctx, mod, builder, "eiwa_exc_active_table_set", ptr_null);
        _ = llvm.LLVMBuildBr(builder, frame.after_bb);
        llvm.LLVMPositionBuilderAtEnd(builder, propagate_bb);
        try emitRethrowException(ctx, mod, builder, func_val, exc_val);
    }

    llvm.LLVMPositionBuilderAtEnd(builder, frame.after_bb);
}

pub fn emitStatement(
    ctx: llvm.LLVMContextRef,
    mod: llvm.LLVMModuleRef,
    builder: llvm.LLVMBuilderRef,
    func_val: llvm.LLVMValueRef,
    scope: *std.StringHashMap(llvm.LLVMValueRef),
    structs: *std.StringHashMap(core.StructInfo),
    libs: *const std.StringHashMap(std.StringHashMap([]const u8)),
    node: *ast.ASTNode,
    declared_ret: ?*const eiwa_types.EiwaType,
) anyerror!void {
    switch (node.data) {
        .var_decl => |v| {
            const name = v.resolved_c_name orelse v.name;
            const res_type = node.resolved_type orelse return error.MissingTypeForVarDecl;

            // A `val`/`var` of type Void has no storage — its initializer is
            // evaluated purely for side effects (mirrors the C backend, which
            // emits `foo();` with no `result` variable). Reads of such a
            // variable (e.g. `result is Void`) are handled by the identifier /
            // `is` paths (constant VoidTypeKind checks).
            if (res_type.* == .Void) {
                if (v.initializer) |init_node| {
                    _ = try expression.emitExpression(ctx, mod, builder, scope, structs, libs, init_node);
                }
                // Still bind the name to a dummy so a later read of the
                // variable resolves instead of failing with VariableNotFound
                // (which would stub the whole function). The coroutine await
                // hoist produces `val __awaitN = <task>.result!!` for a Void
                // task (`Void? !!` -> Void); the binding is side-effect-only,
                // but the name must exist for the trailing reference.
                const ptr_type = llvm.LLVMPointerTypeInContext(ctx, 0);
                const name_z = try std.heap.page_allocator.dupeZ(u8, name);
                defer std.heap.page_allocator.free(name_z);
                const dummy = allocInEntryBlock(ctx, builder, ptr_type, name_z.ptr);
                _ = llvm.LLVMBuildStore(builder, llvm.LLVMConstNull(ptr_type), dummy);
                try scope.put(name, dummy);
                if (!std.mem.eql(u8, name, v.name)) {
                    try scope.put(v.name, dummy);
                }
                return;
            }

            const is_contract = types_mapping.isContractType(res_type.*, expression.global_contracts_ast_ptr);
            const llvm_type = if (is_contract) types_mapping.getFatPointerType(ctx) else types_mapping.getLLVMType(ctx, res_type.*);

            const name_z = try std.heap.page_allocator.dupeZ(u8, name);
            defer std.heap.page_allocator.free(name_z);

            if (v.is_boxed) {
                // Boxed var: allocate a heap cell via GC_malloc (or malloc) and
                // store the pointer in a stack alloca. The scope entry is alloca(ptr);
                // reads load ptr from alloca then load value from ptr;
                // writes load ptr from alloca then store value into ptr.
                const ptr_type = llvm.LLVMPointerTypeInContext(ctx, 0);
                const malloc_fn = core.getHeapAllocFn(mod);
                const malloc_type = llvm.LLVMGlobalGetValueType(malloc_fn);
                // Allocate dynamic cell size matching the exact LLVM type layout
                const cell_size = llvm.LLVMSizeOf(llvm_type);
                var malloc_args = [_]llvm.LLVMValueRef{cell_size};
                const box_ptr = llvm.LLVMBuildCall2(builder, malloc_type, malloc_fn, &malloc_args, 1, "box_ptr");

                if (v.initializer) |init_node| {
                    var init_val = try expression.emitExpression(ctx, mod, builder, scope, structs, libs, init_node);
                    init_val = expression.coerceToNullableScalar(ctx, mod, builder, init_val, res_type);
                    init_val = expression.coerceArg(builder, init_val, llvm_type);
                    if (expression.storeValue(init_val, llvm_type)) |sv| {
                        _ = llvm.LLVMBuildStore(builder, sv, box_ptr);
                    }
                }

                // Stack alloca holds the box pointer
                const alloca_ptr = allocInEntryBlock(ctx, builder, ptr_type, name_z.ptr);
                _ = llvm.LLVMBuildStore(builder, box_ptr, alloca_ptr);
                try scope.put(name, alloca_ptr);
                if (!std.mem.eql(u8, name, v.name)) {
                    try scope.put(v.name, alloca_ptr);
                }
            } else {
                const alloca_ptr = allocInEntryBlock(ctx, builder, llvm_type, name_z.ptr);
                try scope.put(name, alloca_ptr);
                if (!std.mem.eql(u8, name, v.name)) {
                    try scope.put(v.name, alloca_ptr);
                }

                if (v.initializer) |init_node| {
                    var val = try expression.emitExpression(ctx, mod, builder, scope, structs, libs, init_node);
                    // isContractType sees through unions: take the name from the stripped variant.
                    var vtable_target: ?*const eiwa_types.EiwaType = null;
                    if (is_contract) {
                        vtable_target = res_type;
                        if (res_type.* == .Union) {
                            vtable_target = eiwa_types.stripNull(res_type);
                        }
                    }
                    // Union targets pin the member descriptor, like returns above.
                    const is_union_target = types_mapping.isRegisteredUnion(res_type.*, expression.global_unions_ast_ptr);
                    if (is_union_target) {
                        if (init_node.resolved_type) |init_rt| {
                            const fat_t = types_mapping.getFatPointerType(ctx);
                            if (llvm.LLVMTypeOf(val) != fat_t) {
                                const init_base = eiwa_types.extractBaseType(init_rt).*;
                                if (init_base == .Custom) {
                                    val = expression.coerceToUnion(ctx, mod, builder, val, init_base.Custom) catch val;
                                } else if (init_base == .String) {
                                    val = expression.coerceToUnion(ctx, mod, builder, val, "String") catch val;
                                } else if (init_base == .Int or init_base == .Double or init_base == .Bool) {
                                    val = expression.coerceToUnion(ctx, mod, builder, val, @tagName(init_base)) catch val;
                                }
                            }
                        }
                    }
                    if (vtable_target) |vt| {
                        const contract_name = switch (vt.*) {
                            .Custom => |n| n,
                            .GenericInstance => |gi| gi.base_name,
                            else => "",
                        };
                        if (init_node.resolved_type) |init_rt| {
                            // Concrete init only; other inits already carry (or correctly lack) a vtable.
                            const init_stripped = eiwa_types.stripNull(init_rt);
                            if (!types_mapping.isContractType(init_stripped.*, expression.global_contracts_ast_ptr) and init_stripped.* != .Null) {
                                if (expression.concreteCNameForVtable(init_stripped)) |init_c_name| {
                                    if (contract_name.len > 0) {
                                        var data_val = val;
                                        if (llvm.LLVMTypeOf(val) == types_mapping.getFatPointerType(ctx)) {
                                            // Already null-filled: rebuild with the real vtable.
                                            data_val = llvm.LLVMBuildExtractValue(builder, val, 0, "union_data");
                                        }
                                        val = try expression.coerceToContract(ctx, mod, builder, data_val, init_c_name, contract_name);
                                    }
                                }
                            }
                        }
                    }
                    val = expression.coerceToNullableScalar(ctx, mod, builder, val, res_type);
                    val = expression.coerceCollectionArg(builder, structs, val, init_node.resolved_type, res_type);
                    val = expression.coerceArg(builder, val, llvm_type);
                    if (expression.storeValue(val, llvm_type)) |sv| {
                        _ = llvm.LLVMBuildStore(builder, sv, alloca_ptr);
                    }
                }
            }
        },
        .assignment => |assign| {
            // Class property assignment (implicit or explicit this.field = value)
            if (assign.is_class_property) {
                const this_ptr = scope.get("this") orelse return error.VariableNotFound;
                const ptr_type = llvm.LLVMPointerTypeInContext(ctx, 0);
                const this_val = llvm.LLVMBuildLoad2(builder, ptr_type, this_ptr, "this_val_assign");
                const cur_parent_fn = llvm.LLVMGetBasicBlockParent(llvm.LLVMGetInsertBlock(builder));
                const cur_fn_name_ptr = llvm.LLVMGetValueName(cur_parent_fn);
                const cur_fn_name = std.mem.span(cur_fn_name_ptr);

                var selected_struct: ?core.StructInfo = null;
                var selected_f_idx: usize = 0;

                var target_type_name: ?[]const u8 = assign.owner_type_c_name;
                if (target_type_name == null or structs.get(target_type_name.?) == null) {
                    if (std.mem.lastIndexOfScalar(u8, cur_fn_name, '_')) |idx| {
                        target_type_name = cur_fn_name[0..idx];
                    }
                }

                if (target_type_name) |t_name| {
                    if (structs.get(t_name)) |s_info| {
                        for (s_info.field_names, 0..) |f_name, f_idx| {
                            if (std.mem.eql(u8, f_name, assign.name)) {
                                selected_struct = s_info;
                                selected_f_idx = f_idx;
                                break;
                            }
                        }
                    }
                }

                if (selected_struct == null and target_type_name != null) {
                    const t_name = target_type_name.?;
                    const suffix = try std.fmt.allocPrint(std.heap.page_allocator, "_{s}", .{t_name});
                    defer std.heap.page_allocator.free(suffix);
                    const suffix_type = try std.fmt.allocPrint(std.heap.page_allocator, "_{s}_type", .{t_name});
                    defer std.heap.page_allocator.free(suffix_type);
                    const type_suffix = try std.fmt.allocPrint(std.heap.page_allocator, "{s}_type", .{t_name});
                    defer std.heap.page_allocator.free(type_suffix);
                    var it = structs.iterator();
                    while (it.next()) |entry| {
                        const k = entry.key_ptr.*;
                        if (std.mem.endsWith(u8, k, suffix) or std.mem.endsWith(u8, k, suffix_type) or std.mem.eql(u8, k, type_suffix) or std.mem.endsWith(u8, k, t_name) or std.mem.eql(u8, k, t_name)) {
                            const s_info = entry.value_ptr.*;
                            for (s_info.field_names, 0..) |f_name, f_idx| {
                                if (std.mem.eql(u8, f_name, assign.name)) {
                                    selected_struct = s_info;
                                    selected_f_idx = f_idx;
                                    break;
                                }
                            }
                            if (selected_struct != null) break;
                        }
                    }
                }

                if (selected_struct == null) {
                    var s_it = structs.iterator();
                    while (s_it.next()) |e| {
                        const s_name = e.key_ptr.*;
                        const s_info = e.value_ptr.*;
                        if (std.mem.startsWith(u8, cur_fn_name, s_name)) {
                            for (s_info.field_names, 0..) |f_name, f_idx| {
                                if (std.mem.eql(u8, f_name, assign.name)) {
                                    selected_struct = s_info;
                                    selected_f_idx = f_idx;
                                    break;
                                }
                            }
                            if (selected_struct != null) break;
                        }
                    }
                }


                if (selected_struct) |s_info| {
                    const val = try expression.emitExpression(ctx, mod, builder, scope, structs, libs, assign.value);
                    const field_ptr = llvm.LLVMBuildStructGEP2(builder, s_info.struct_type, this_val, @intCast(selected_f_idx), "assign_field_ptr");
                    if (expression.storeValue(val, s_info.field_types[selected_f_idx])) |sv| {
                        _ = llvm.LLVMBuildStore(builder, sv, field_ptr);
                    }
                    return;
                }
                expression.last_failed_lookup = .{ .name = assign.name, .line = node.line, .column = node.column };
                return error.PropertyNotFound;
            }

            const val = try expression.emitExpression(ctx, mod, builder, scope, structs, libs, assign.value);

            const alloca_ptr = scope.get(assign.name) orelse {
                if (core.verbose) std.debug.print("LLVM Emitter Error: Cannot assign to undeclared variable '{s}'.\n", .{assign.name});
                return error.VariableNotFound;
            };

            if (assign.is_boxed) {
                const ptr_type = llvm.LLVMPointerTypeInContext(ctx, 0);
                const box_ptr = llvm.LLVMBuildLoad2(builder, ptr_type, alloca_ptr, "box_ptr_load");
                const target_t = types_mapping.getFatPointerType(ctx);
                const box_val = expression.coerceArg(builder, val, target_t);
                if (expression.storeValue(box_val, target_t)) |sv| {
                    _ = llvm.LLVMBuildStore(builder, sv, box_ptr);
                }
            } else {
                const target_t = llvm.LLVMGetAllocatedType(alloca_ptr);
                const coerced_val = expression.coerceArg(builder, val, target_t);
                if (expression.storeValue(coerced_val, target_t)) |sv| {
                    _ = llvm.LLVMBuildStore(builder, sv, alloca_ptr);
                }
            }
        },
        .if_expr => |if_node| {
            var cond_val = try expression.emitExpression(ctx, mod, builder, scope, structs, libs, if_node.condition);
            const cond_type = llvm.LLVMTypeOf(cond_val);
            if (llvm.LLVMGetTypeKind(cond_type) == llvm.LLVMPointerTypeKind) {
                cond_val = llvm.LLVMBuildIsNotNull(builder, cond_val, "cond_ptr_bool");
            } else if (llvm.LLVMGetTypeKind(cond_type) == llvm.LLVMIntegerTypeKind and llvm.LLVMGetIntTypeWidth(cond_type) != 1) {
                cond_val = llvm.LLVMBuildICmp(builder, llvm.LLVMIntNE, cond_val, llvm.LLVMConstNull(cond_type), "cond_int_bool");
            }

            const then_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "if.then");
            const else_bb = if (if_node.else_branch != null) llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "if.else") else null;
            const merge_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "if.merge");

            _ = llvm.LLVMBuildCondBr(builder, cond_val, then_bb, else_bb orelse merge_bb);

            // Emit then branch
            llvm.LLVMPositionBuilderAtEnd(builder, then_bb);
            const narrow_r = try expression.fattenNarrowedIfNeeded(ctx, mod, builder, scope, structs, libs, if_node.condition);
            try emitStatement(ctx, mod, builder, func_val, scope, structs, libs, if_node.then_branch, declared_ret);
            expression.restoreNarrowed(scope, narrow_r);
            if (llvm.LLVMGetBasicBlockTerminator(llvm.LLVMGetInsertBlock(builder)) == null) {
                _ = llvm.LLVMBuildBr(builder, merge_bb);
            }

            // Emit else branch if present
            if (if_node.else_branch) |else_branch| {
                if (else_bb) |eb| {
                    llvm.LLVMPositionBuilderAtEnd(builder, eb);
                    try emitStatement(ctx, mod, builder, func_val, scope, structs, libs, else_branch, declared_ret);
                    if (llvm.LLVMGetBasicBlockTerminator(llvm.LLVMGetInsertBlock(builder)) == null) {
                        _ = llvm.LLVMBuildBr(builder, merge_bb);
                    }
                }
            }

            llvm.LLVMPositionBuilderAtEnd(builder, merge_bb);
        },
        .while_stmt => |w| {
            const cond_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "while.cond");
            const body_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "while.body");
            const after_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "while.after");

            _ = llvm.LLVMBuildBr(builder, cond_bb);

            // Condition block
            llvm.LLVMPositionBuilderAtEnd(builder, cond_bb);
            var cond_val = try expression.emitExpression(ctx, mod, builder, scope, structs, libs, w.condition);
            const cond_type = llvm.LLVMTypeOf(cond_val);
            if (llvm.LLVMGetTypeKind(cond_type) == llvm.LLVMPointerTypeKind) {
                cond_val = llvm.LLVMBuildIsNotNull(builder, cond_val, "cond_ptr_bool");
            } else if (llvm.LLVMGetTypeKind(cond_type) == llvm.LLVMIntegerTypeKind and llvm.LLVMGetIntTypeWidth(cond_type) != 1) {
                cond_val = llvm.LLVMBuildICmp(builder, llvm.LLVMIntNE, cond_val, llvm.LLVMConstNull(cond_type), "cond_int_bool");
            }
            _ = llvm.LLVMBuildCondBr(builder, cond_val, body_bb, after_bb);

            // Body block
            llvm.LLVMPositionBuilderAtEnd(builder, body_bb);
            try loop_stack.push(func_val, after_bb, null);
            defer loop_stack.pop();
            try emitStatement(ctx, mod, builder, func_val, scope, structs, libs, w.body, declared_ret);
            if (llvm.LLVMGetBasicBlockTerminator(llvm.LLVMGetInsertBlock(builder)) == null) {
                _ = llvm.LLVMBuildBr(builder, cond_bb);
            }

            // After block
            llvm.LLVMPositionBuilderAtEnd(builder, after_bb);
        },
        .for_stmt => |f| {
            if (f.collect) return error.ForValueAsStatement;
            try emitForLoop(ctx, mod, builder, func_val, scope, structs, libs, node, declared_ret, null);
        },
        .return_stmt => |ret| {
            if (ret.value) |val_node| {
                // Phase 90: `return throw E` diverges like a bare throw.
                if (val_node.data == .throw_stmt) {
                    try emitThrowStmt(ctx, mod, builder, func_val, scope, structs, libs, val_node);
                } else {
                    try emitReturnValue(ctx, mod, builder, func_val, scope, structs, libs, val_node, declared_ret);
                }
            } else {
                try emitReturnPops(ctx, mod, builder, func_val);
                // `return` inside `init {}`/top-level code lands in `main`, which
                // returns i32: a bare `ret void` there is invalid IR.
                const ret_type = llvm.LLVMGetReturnType(llvm.LLVMGlobalGetValueType(func_val));
                if (llvm.LLVMGetTypeKind(ret_type) == llvm.LLVMVoidTypeKind) {
                    _ = llvm.LLVMBuildRetVoid(builder);
                } else {
                    _ = llvm.LLVMBuildRet(builder, llvm.LLVMConstNull(ret_type));
                }
            }
        },
        .break_stmt => |b| {
            if (loop_stack.innermostFor(func_val)) |frame| {
                if (b.value) |val_node| {
                    if (val_node.data == .throw_stmt) {
                        try emitThrowStmt(ctx, mod, builder, func_val, scope, structs, libs, val_node);
                    } else if (frame.collect) |ci| {
                        // `break v` appends and ends the collection.
                        var v = try expression.emitExpression(ctx, mod, builder, scope, structs, libs, val_node);
                        v = expression.coerceArg(builder, v, ci.elem_type);
                        _ = try expression.emitBufferPushRaw(ctx, mod, builder, ci.buf_addr, v, ci.elem_type, ci.elem_stride);
                        try emitLeavePops(ctx, mod, builder, func_val);
                        _ = llvm.LLVMBuildBr(builder, frame.after_bb);
                    } else {
                        // Loop target: evaluate and discard.
                        _ = try expression.emitExpression(ctx, mod, builder, scope, structs, libs, val_node);
                        try emitLeavePops(ctx, mod, builder, func_val);
                        _ = llvm.LLVMBuildBr(builder, frame.after_bb);
                    }
                } else {
                    try emitLeavePops(ctx, mod, builder, func_val);
                    _ = llvm.LLVMBuildBr(builder, frame.after_bb);
                }
            } else if (b.value) |val_node| {
                if (val_node.data == .throw_stmt) {
                    try emitThrowStmt(ctx, mod, builder, func_val, scope, structs, libs, val_node);
                } else {
                    try emitReturnValue(ctx, mod, builder, func_val, scope, structs, libs, val_node, declared_ret);
                }
            } else if (b.is_lambda_break) {
                try emitReturnPops(ctx, mod, builder, func_val);
                _ = llvm.LLVMBuildRetVoid(builder);
            } else {
                return error.BreakOutsideLoop;
            }
        },
        .throw_stmt => {
            try emitThrowStmt(ctx, mod, builder, func_val, scope, structs, libs, node);
        },
        .try_stmt => |ts| {
            const frame = try emitTryBegin(ctx, mod, builder, func_val);
            const after_bb = frame.after_bb;
            try tryPush(func_val);

            try emitStatement(ctx, mod, builder, func_val, scope, structs, libs, ts.body, declared_ret);
            if (llvm.LLVMGetBasicBlockTerminator(llvm.LLVMGetInsertBlock(builder)) == null) {
                try emitTryPop(ctx, mod, builder);
                _ = llvm.LLVMBuildBr(builder, after_bb);
            }

            try emitTryCatches(ctx, mod, builder, func_val, scope, structs, libs, ts.catches, frame, null, declared_ret);
        },
        .block => |blk| {
            for (blk.statements) |stmt| {
                if (llvm.LLVMGetBasicBlockTerminator(llvm.LLVMGetInsertBlock(builder)) != null) break;
                try emitStatement(ctx, mod, builder, func_val, scope, structs, libs, stmt, declared_ret);
            }
        },
        .program => |prog| {
            for (prog.statements) |stmt| {
                if (llvm.LLVMGetBasicBlockTerminator(llvm.LLVMGetInsertBlock(builder)) != null) break;
                try emitStatement(ctx, mod, builder, func_val, scope, structs, libs, stmt, declared_ret);
            }
        },
        .fun_decl, .import_stmt, .test_decl, .type_decl, .contract_decl, .skill_decl, .object_decl, .enum_decl, .union_decl, .lib_decl => {},
        else => {
            _ = try expression.emitExpression(ctx, mod, builder, scope, structs, libs, node);
        },
    }
}

/// Shared `for`-in emission over NativeArray/List raw buffers (slot 0 =
/// size, slots 2.. = elements). With `collect`, each normally-completed
/// iteration appends its trailing value to the collection buffer.
fn emitForLoop(
    ctx: llvm.LLVMContextRef,
    mod: llvm.LLVMModuleRef,
    builder: llvm.LLVMBuilderRef,
    func_val: llvm.LLVMValueRef,
    scope: *std.StringHashMap(llvm.LLVMValueRef),
    structs: *std.StringHashMap(core.StructInfo),
    libs: *const std.StringHashMap(std.StringHashMap([]const u8)),
    node: *ast.ASTNode,
    declared_ret: ?*const eiwa_types.EiwaType,
    collect: ?ForCollect,
) anyerror!void {
    const f = node.data.for_stmt;
    // For-in over NativeArray/List on the raw buffer layout
    // (slot 0 = size, slots 2.. = elements). Item values are loaded as
    // i64 slots and bitcast to pointers when the element type is a
    // reference type. LLVM-SPECIFIC (NOT inherited from C): the C
    // transpiler iterated EiwaArray struct fields (data/length).
    const arr_rt = if (f.iterable.resolved_type) |rt| rt.* else return error.UnsupportedForIterable;
    if (arr_rt != .Array and arr_rt != .Custom) return error.UnsupportedForIterable;

    const i64_type = llvm.LLVMInt64TypeInContext(ctx);
    const arr_val = try expression.emitExpression(ctx, mod, builder, scope, structs, libs, f.iterable);

    var idx0 = [_]llvm.LLVMValueRef{llvm.LLVMConstInt(i64_type, 0, 0)};
    const size_ptr = llvm.LLVMBuildGEP2(builder, i64_type, arr_val, &idx0, 1, "for_size_ptr");
    const size_val = llvm.LLVMBuildLoad2(builder, i64_type, size_ptr, "for_size");

    const i_ptr = allocInEntryBlock(ctx, builder, i64_type, "for_i");
    _ = llvm.LLVMBuildStore(builder, llvm.LLVMConstInt(i64_type, 0, 0), i_ptr);

    const cond_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "for.cond");
    const body_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "for.body");
    const after_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "for.after");

    _ = llvm.LLVMBuildBr(builder, cond_bb);

    llvm.LLVMPositionBuilderAtEnd(builder, cond_bb);
    const i_cur = llvm.LLVMBuildLoad2(builder, i64_type, i_ptr, "for_i_cur");
    const cond = llvm.LLVMBuildICmp(builder, llvm.LLVMIntSLT, i_cur, size_val, "for_cond");
    _ = llvm.LLVMBuildCondBr(builder, cond, body_bb, after_bb);

    llvm.LLVMPositionBuilderAtEnd(builder, body_bb);
    const i_body = llvm.LLVMBuildLoad2(builder, i64_type, i_ptr, "for_i_body");
    var source_index = i_body;
    if (f.reverse) {
        const rev_last = llvm.LLVMBuildSub(builder, size_val, llvm.LLVMConstInt(i64_type, 1, 0), "for_rev_last");
        source_index = llvm.LLVMBuildSub(builder, rev_last, i_body, "for_rev_idx");
    }
    // Load the element using the array's element stride/type (mirrors the
    // index path): contract elements are 16-byte fat pointers {data,
    // vtable}, so loading them as i64 slots would truncate the vtable.
    const elem_type = expression.arrayElemLLVMType(ctx, f.iterable.resolved_type);
    const elem_stride = expression.arrayElemStride(ctx, elem_type);
    const for_elem_name = try std.heap.page_allocator.dupeZ(u8, "for_elem_ptr");
    defer std.heap.page_allocator.free(for_elem_name);
    const elem_ptr = expression.arrayElemTypedPtr(builder, ctx, arr_val, source_index, elem_type, elem_stride, for_elem_name.ptr);
    var item_val = llvm.LLVMBuildLoad2(builder, elem_type, elem_ptr, "for_item");
    // Only when the element type fell back to an i64 slot (arrayElemLLVMType
    // could not resolve it): reconstruct ref/double values the old way.
    if (llvm.LLVMGetTypeKind(elem_type) == llvm.LLVMIntegerTypeKind and arr_rt == .Array) {
        const elem_t = arr_rt.Array.*;
        if (elem_t == .Custom or elem_t == .String or elem_t == .Pointer or elem_t == .Array or elem_t == .Union or elem_t == .Function) {
            item_val = llvm.LLVMBuildIntToPtr(builder, item_val, llvm.LLVMPointerTypeInContext(ctx, 0), "for_item_ptr");
        } else if (elem_t == .Double) {
            item_val = llvm.LLVMBuildBitCast(builder, item_val, llvm.LLVMDoubleTypeInContext(ctx), "for_item_double");
        }
    }

    var loop_scope = std.StringHashMap(llvm.LLVMValueRef).init(scope.allocator);
    defer loop_scope.deinit();
    var scope_it = scope.iterator();
    while (scope_it.next()) |entry| {
        try loop_scope.put(entry.key_ptr.*, entry.value_ptr.*);
    }
    // The item lives in an alloca (like function params and var decls)
    // so the identifier path loads it correctly instead of treating a
    // direct pointer value as an alloca address.
    if (f.index_name) |idx_name| {
        const idx_name_z = try std.heap.page_allocator.dupeZ(u8, idx_name);
        defer std.heap.page_allocator.free(idx_name_z);
        const idx_alloca = allocInEntryBlock(ctx, builder, i64_type, idx_name_z.ptr);
        _ = llvm.LLVMBuildStore(builder, i_body, idx_alloca);
        try loop_scope.put(idx_name, idx_alloca);
    }

    const item_type = llvm.LLVMTypeOf(item_val);
    const item_name_z = try std.heap.page_allocator.dupeZ(u8, f.item_name);
    defer std.heap.page_allocator.free(item_name_z);
    const item_alloca = allocInEntryBlock(ctx, builder, item_type, item_name_z.ptr);
    _ = llvm.LLVMBuildStore(builder, item_val, item_alloca);
    try loop_scope.put(f.item_name, item_alloca);

            try loop_stack.push(func_val, after_bb, collect);
            defer loop_stack.pop();
            if (collect != null and f.body.data == .block and f.body.data.block.statements.len > 0) {
                // Phase 76: all but the trailing statement run for effects;
                // the trailing value is evaluated once at the bottom (never
                // twice — it may carry side effects). Mirrors lambda bodies.
                const stmts = f.body.data.block.statements;
                for (stmts[0 .. stmts.len - 1]) |stmt| {
                    try emitStatement(ctx, mod, builder, func_val, &loop_scope, structs, libs, stmt, declared_ret);
                }
            } else {
                try emitStatement(ctx, mod, builder, func_val, &loop_scope, structs, libs, f.body, declared_ret);
            }

            // Collect the iteration value (skipped when the body broke out).
            if (collect) |ci| {
                if (llvm.LLVMGetBasicBlockTerminator(llvm.LLVMGetInsertBlock(builder)) == null) {
                    try emitForIterValue(ctx, mod, builder, &loop_scope, structs, libs, ci);
                }
            }

    const i_next = llvm.LLVMBuildAdd(builder, i_body, llvm.LLVMConstInt(i64_type, 1, 0), "for_i_next");
    _ = llvm.LLVMBuildStore(builder, i_next, i_ptr);
    if (llvm.LLVMGetBasicBlockTerminator(llvm.LLVMGetInsertBlock(builder)) == null) {
        _ = llvm.LLVMBuildBr(builder, cond_bb);
    }

    llvm.LLVMPositionBuilderAtEnd(builder, after_bb);
}

/// Evaluates a collecting `for` body's trailing value and appends it,
/// skipping nulls for nullable (`T?`) iteration types.
fn emitForIterValue(
    ctx: llvm.LLVMContextRef,
    mod: llvm.LLVMModuleRef,
    builder: llvm.LLVMBuilderRef,
    scope: *std.StringHashMap(llvm.LLVMValueRef),
    structs: *std.StringHashMap(core.StructInfo),
    libs: *const std.StringHashMap(std.StringHashMap([]const u8)),
    ci: ForCollect,
) anyerror!void {
    var val = try expression.emitExpression(ctx, mod, builder, scope, structs, libs, ci.trailing);
    if (ci.trailing.resolved_type) |trt| {
        val = expression.coerceToNullableScalar(ctx, mod, builder, val, trt);
    }
    val = expression.coerceArg(builder, val, ci.elem_type);
    if (ci.nullable and llvm.LLVMGetTypeKind(llvm.LLVMTypeOf(val)) == llvm.LLVMPointerTypeKind) {
        const is_null = llvm.LLVMBuildIsNull(builder, val, "for_val_is_null");
        const cur_bb = llvm.LLVMGetInsertBlock(builder);
        const func_val = llvm.LLVMGetBasicBlockParent(cur_bb);
        const append_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "for.append");
        const skip_bb = llvm.LLVMAppendBasicBlockInContext(ctx, func_val, "for.skip");
        _ = llvm.LLVMBuildCondBr(builder, is_null, skip_bb, append_bb);
        llvm.LLVMPositionBuilderAtEnd(builder, append_bb);
        _ = try expression.emitBufferPushRaw(ctx, mod, builder, ci.buf_addr, val, ci.elem_type, ci.elem_stride);
        _ = llvm.LLVMBuildBr(builder, skip_bb);
        llvm.LLVMPositionBuilderAtEnd(builder, skip_bb);
        return;
    }
    _ = try expression.emitBufferPushRaw(ctx, mod, builder, ci.buf_addr, val, ci.elem_type, ci.elem_stride);
}

/// Emits a value-positioned `for`: collects iteration values into a fresh
/// buffer, then wraps it as `List<T>`.
pub fn emitForCollect(
    ctx: llvm.LLVMContextRef,
    mod: llvm.LLVMModuleRef,
    builder: llvm.LLVMBuilderRef,
    func_val: llvm.LLVMValueRef,
    scope: *std.StringHashMap(llvm.LLVMValueRef),
    structs: *std.StringHashMap(core.StructInfo),
    libs: *const std.StringHashMap(std.StringHashMap([]const u8)),
    node: *ast.ASTNode,
) anyerror!llvm.LLVMValueRef {
    const f = node.data.for_stmt;
    if (!f.collect) return error.ForStatementAsValue;
    const trailing = blk: {
        if (f.body.data != .block) break :blk f.body;
        const stmts = f.body.data.block.statements;
        if (stmts.len == 0) return error.ForValueMissingTrailing;
        break :blk stmts[stmts.len - 1];
    };
    const trailing_rt = trailing.resolved_type orelse return error.MissingTypeForForValue;
    const elem_type = types_mapping.getLLVMTypeWithContracts(ctx, trailing_rt.*, expression.global_contracts_ast_ptr);
    const elem_stride = expression.arrayElemStride(ctx, elem_type);

    // Fresh collection buffer: size = 0, capacity = 0 (first push grows to 4,
    // same as `NativeArray.push`). Atomic only for provably raw scalars.
    // The address lives in an alloca so pushes
    // can write back the (possibly reallocated) pointer.
    const i64_type = llvm.LLVMInt64TypeInContext(ctx);
    const ptr_type = llvm.LLVMPointerTypeInContext(ctx, 0);
    const malloc_fn = if (core.isAtomicElemEiwaType(trailing_rt)) core.getHeapAllocAtomicFn(mod) else core.getHeapAllocFn(mod);
    const malloc_type = llvm.LLVMGlobalGetValueType(malloc_fn);
    var malloc_args = [_]llvm.LLVMValueRef{llvm.LLVMConstInt(i64_type, 16, 0)};
    const buf_val = llvm.LLVMBuildCall2(builder, malloc_type, malloc_fn, &malloc_args, 1, "for_buf");
    var zero_idx = [_]llvm.LLVMValueRef{llvm.LLVMConstInt(i64_type, 0, 0)};
    const size_ptr = llvm.LLVMBuildGEP2(builder, i64_type, buf_val, &zero_idx, 1, "for_buf_size");
    _ = llvm.LLVMBuildStore(builder, llvm.LLVMConstInt(i64_type, 0, 0), size_ptr);
    var one_idx = [_]llvm.LLVMValueRef{llvm.LLVMConstInt(i64_type, 1, 0)};
    const cap_ptr = llvm.LLVMBuildGEP2(builder, i64_type, buf_val, &one_idx, 1, "for_buf_cap");
    _ = llvm.LLVMBuildStore(builder, llvm.LLVMConstInt(i64_type, 0, 0), cap_ptr);
    const buf_addr = allocInEntryBlock(ctx, builder, ptr_type, "for_buf_addr");
    _ = llvm.LLVMBuildStore(builder, buf_val, buf_addr);

    const ci = ForCollect{
        .buf_addr = buf_addr,
        .elem_type = elem_type,
        .elem_stride = elem_stride,
        .nullable = eiwa_types.isNullable(trailing_rt),
        .trailing = trailing,
    };
    try emitForLoop(ctx, mod, builder, func_val, scope, structs, libs, node, null, ci);

    const final_buf = llvm.LLVMBuildLoad2(builder, ptr_type, buf_addr, "for_buf_final");
    return expression.wrapBufferAsList(ctx, mod, builder, structs, node.resolved_type, final_buf);
}
