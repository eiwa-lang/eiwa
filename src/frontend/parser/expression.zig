const std = @import("std");
const compat = @import("../../core/compat.zig");
const ArrayList = compat.ArrayList;
const ast = @import("../../core/ast.zig");
const diagnostics = @import("../../core/diagnostics.zig");
const ASTNode = ast.ASTNode;
const TokenType = ast.TokenType;
const Parser = @import("core.zig").Parser;

pub fn expression(self: *Parser) anyerror!*ASTNode {
    return try self.assignment();
}

pub fn assignment(self: *Parser) anyerror!*ASTNode {
    const expr = try self.ternary();

    if (self.match(.eq)) {
        const line = self.previous.line;
        const col = self.previous.column;

        // Value slot only: `x = for (...) { ... }` (`for` stays out of
        // general expressions: call args, operands, conditions).
        const value = if (self.match(.kw_for)) try self.forStatement() else try self.assignment();

        if (expr.data == .identifier) {
            const name = expr.data.identifier.name;
            return try self.createNodeAt(.{ .assignment = .{ .name = name, .value = value } }, line, col);
        } else if (expr.data == .get_expr) {
            return try self.createNodeAt(.{ .set_expr = .{ 
                .object = expr.data.get_expr.object, 
                .name = expr.data.get_expr.name, 
                .is_safe = expr.data.get_expr.is_safe,
                .value = value 
            } }, line, col);
        } else if (expr.data == .index_expr) {
            return try self.createNodeAt(.{ .index_set_expr = .{
                .object = expr.data.index_expr.object,
                .index = expr.data.index_expr.index,
                .value = value
            } }, line, col);
        }

        self.errorAtCurrent("Invalid assignment target.");
    }

    return expr;
}

pub fn ternary(self: *Parser) anyerror!*ASTNode {
    const expr = try self.elvis();

    if (self.match(.question)) {
        const line = self.previous.line;
        const col = self.previous.column;
        
        const then_branch = try self.expression();
        
        var else_branch: ?*ASTNode = null;
        if (self.match(.colon)) {
            else_branch = try self.ternary();
        }
        
        return try self.createNodeAt(.{ .ternary_expr = .{
            .condition = expr,
            .then_branch = then_branch,
            .else_branch = else_branch,
        } }, line, col);
    }

    return expr;
}

pub fn elvis(self: *Parser) anyerror!*ASTNode {
    var expr = try self.logicOr();

    while (self.match(.elvis)) {
        const op = self.previous.token_type;
        const line = self.previous.line;
        const col = self.previous.column;
        const right = try self.logicOr();
        expr = try self.createNodeAt(.{ .binary_expr = .{ .left = expr, .op = op, .right = right } }, line, col);
    }
    return expr;
}

pub fn logicOr(self: *Parser) anyerror!*ASTNode {
    var expr = try self.logicAnd();

    while (self.match(.or_or)) {
        const op = self.previous.token_type;
        const line = self.previous.line;
        const col = self.previous.column;
        const right = try self.logicAnd();
        expr = try self.createNodeAt(.{ .binary_expr = .{ .left = expr, .op = op, .right = right } }, line, col);
    }
    return expr;
}

pub fn logicAnd(self: *Parser) anyerror!*ASTNode {
    var expr = try self.equality();

    while (self.match(.and_and)) {
        const op = self.previous.token_type;
        const line = self.previous.line;
        const col = self.previous.column;
        const right = try self.equality();
        expr = try self.createNodeAt(.{ .binary_expr = .{ .left = expr, .op = op, .right = right } }, line, col);
    }
    return expr;
}

pub fn equality(self: *Parser) anyerror!*ASTNode {
    var expr = try self.ofOperator();

    while (self.match(.eq_eq) or self.match(.bang_eq)) {
        const op = self.previous.token_type;
        const line = self.previous.line;
        const col = self.previous.column;
        const right = try self.ofOperator();
        expr = try self.createNodeAt(.{ .binary_expr = .{ .left = expr, .op = op, .right = right } }, line, col);
    }
    return expr;
}

pub fn ofOperator(self: *Parser) anyerror!*ASTNode {
    var expr = try self.comparison();

    while (self.match(.kw_of)) {
        const op = self.previous.token_type;
        const line = self.previous.line;
        const col = self.previous.column;
        const right = try self.comparison();
        expr = try self.createNodeAt(.{ .binary_expr = .{ .left = expr, .op = op, .right = right } }, line, col);
    }
    return expr;
}

pub fn comparison(self: *Parser) anyerror!*ASTNode {
    var expr = try self.bitOr();

    while (self.match(.greater) or self.match(.greater_eq) or self.match(.less) or self.match(.less_eq)) {
        const op = self.previous.token_type;
        const line = self.previous.line;
        const col = self.previous.column;
        const right = try self.bitOr();
        expr = try self.createNodeAt(.{ .binary_expr = .{ .left = expr, .op = op, .right = right } }, line, col);
    }
    return expr;
}

pub fn bitOr(self: *Parser) anyerror!*ASTNode {
    var expr = try self.bitXor();

    while (self.match(.pipe)) {
        const op = self.previous.token_type;
        const line = self.previous.line;
        const col = self.previous.column;
        const right = try self.bitXor();
        expr = try self.createNodeAt(.{ .binary_expr = .{ .left = expr, .op = op, .right = right } }, line, col);
    }
    return expr;
}

pub fn bitXor(self: *Parser) anyerror!*ASTNode {
    var expr = try self.bitAnd();

    while (self.match(.caret)) {
        const op = self.previous.token_type;
        const line = self.previous.line;
        const col = self.previous.column;
        const right = try self.bitAnd();
        expr = try self.createNodeAt(.{ .binary_expr = .{ .left = expr, .op = op, .right = right } }, line, col);
    }
    return expr;
}

pub fn bitAnd(self: *Parser) anyerror!*ASTNode {
    var expr = try self.shift();

    while (self.match(.amp)) {
        const op = self.previous.token_type;
        const line = self.previous.line;
        const col = self.previous.column;
        const right = try self.shift();
        expr = try self.createNodeAt(.{ .binary_expr = .{ .left = expr, .op = op, .right = right } }, line, col);
    }
    return expr;
}

pub fn shift(self: *Parser) anyerror!*ASTNode {
    var expr = try self.typeCheckOrCast();

    while (true) {
        if (self.match(.shift_left)) {
            const line = self.previous.line;
            const col = self.previous.column;
            const right = try self.typeCheckOrCast();
            expr = try self.createNodeAt(.{ .binary_expr = .{ .left = expr, .op = .shift_left, .right = right } }, line, col);
            continue;
        }
        if (self.check(.greater)) {
            var temp = self.lexer;
            if (temp.scanToken().token_type != .greater) break;
            const line = self.current.line;
            const col = self.current.column;
            self.advance();
            self.advance();
            const right = try self.typeCheckOrCast();
            expr = try self.createNodeAt(.{ .binary_expr = .{ .left = expr, .op = .shift_right, .right = right } }, line, col);
            continue;
        }
        break;
    }
    return expr;
}

pub fn typeCheckOrCast(self: *Parser) anyerror!*ASTNode {
    var expr = try self.term();

    while (true) {
        if (self.match(.kw_as)) {
            const line = self.previous.line;
            const col = self.previous.column;
            const type_ref = try self.parseType();
            expr = try self.createNodeAt(.{ .as_expr = .{ .value = expr, .type_ref = type_ref } }, line, col);
        } else if (self.check(.kw_is)) {
            var temp_lexer = self.lexer;
            var is_when_branch = false;
            while (true) {
                const tok = temp_lexer.scanToken();
                if (tok.token_type == .arrow) {
                    is_when_branch = true;
                    break;
                }
                if (tok.token_type == .l_brace or tok.token_type == .r_brace or tok.token_type == .eof) {
                    break;
                }
            }
            if (is_when_branch) break;

            _ = self.match(.kw_is);
            const line = self.previous.line;
            const col = self.previous.column;
            const type_ref = try self.parseType();
            expr = try self.createNodeAt(.{ .is_expr = .{ .value = expr, .type_ref = type_ref, .is_not = false } }, line, col);
        } else if (self.check(.kw_not_is)) {
            var temp_lexer = self.lexer;
            var is_when_branch = false;
            while (true) {
                const tok = temp_lexer.scanToken();
                if (tok.token_type == .arrow) {
                    is_when_branch = true;
                    break;
                }
                if (tok.token_type == .l_brace or tok.token_type == .r_brace or tok.token_type == .eof) {
                    break;
                }
            }
            if (is_when_branch) break;

            _ = self.match(.kw_not_is);
            const line = self.previous.line;
            const col = self.previous.column;
            const type_ref = try self.parseType();
            expr = try self.createNodeAt(.{ .is_expr = .{ .value = expr, .type_ref = type_ref, .is_not = true } }, line, col);
        } else {
            break;
        }
    }
    return expr;
}


pub fn term(self: *Parser) anyerror!*ASTNode {
    var expr = try self.factor();

    while (self.match(.minus) or self.match(.plus)) {
        const op = self.previous.token_type;
        const line = self.previous.line;
        const col = self.previous.column;
        const right = try self.factor();
        expr = try self.createNodeAt(.{ .binary_expr = .{ .left = expr, .op = op, .right = right } }, line, col);
    }
    return expr;
}

pub fn factor(self: *Parser) anyerror!*ASTNode {
    var expr = try self.unary();

    while (self.match(.slash) or self.match(.star) or self.match(.percent)) {
        const op = self.previous.token_type;
        const line = self.previous.line;
        const col = self.previous.column;
        const right = try self.unary();
        expr = try self.createNodeAt(.{ .binary_expr = .{ .left = expr, .op = op, .right = right } }, line, col);
    }
    return expr;
}

pub fn unary(self: *Parser) anyerror!*ASTNode {
    if (self.match(.bang) or self.match(.minus) or self.match(.tilde)) {
        const op = self.previous.token_type;
        const line = self.previous.line;
        const col = self.previous.column;
        // `-9223372036854775808` (Int64.MIN) has no positive literal form,
        // so fold it here instead of overflowing in primary().
        if (op == .minus and self.check(.int_literal)) {
            const u = std.fmt.parseInt(u64, self.current.lexeme, 10) catch null;
            if (u == (@as(u64, 1) << 63)) {
                self.advance();
                return try self.createNodeAt(.{ .int_literal = std.math.minInt(i64) }, line, col);
            }
        }
        const right = try self.unary();
        return try self.createNodeAt(.{ .unary_expr = .{ .operator = op, .operand = right } }, line, col);
    }
    return try self.call();
}

pub fn call(self: *Parser) anyerror!*ASTNode {
    var expr = try self.primary();

    if (expr.data == .identifier and self.check(.less)) {
        const saved = self.*;
        self.suppress_errors = true;
        var type_args = ArrayList(*const ast.ASTTypeRef).init(self.allocator);
        var ok = true;

        _ = self.match(.less);
        if (self.check(.greater)) {
            ok = false;
        } else {
            while (true) {
                const arg = self.parseType() catch {
                    ok = false;
                    break;
                };
                try type_args.append(arg);
                if (!self.match(.comma)) break;
            }
        }

        if (ok and self.match(.greater) and (self.check(.l_paren) or self.check(.l_brace))) {
            self.suppress_errors = saved.suppress_errors;
            const owned_type_args = try type_args.toOwnedSlice();
            if (self.match(.l_paren)) {
                expr = try self.finishCall(expr, owned_type_args);
            } else {
                expr = try self.createNodeAt(.{ .call_expr = .{ .callee = expr, .arguments = &.{}, .type_args = owned_type_args } }, self.previous.line, self.previous.column);
            }
            if (self.match(.l_brace)) {
                const line = self.previous.line;
                const col = self.previous.column;
                const lambda = try parseLambdaLiteral(self, line, col);
                if (expr.data == .call_expr) {
                    var new_args = ArrayList(*ASTNode).init(self.allocator);
                    try new_args.appendSlice(expr.data.call_expr.arguments);
                    try new_args.append(lambda);
                    expr.data.call_expr.arguments = try new_args.toOwnedSlice();
                }
            }
        } else {
            self.* = saved;
        }
    }

    while (true) {
        if (self.match(.l_paren)) {
            expr = try self.finishCall(expr, &.{});
            if (self.match(.l_brace)) {
                const line = self.previous.line;
                const col = self.previous.column;
                const lambda = try parseLambdaLiteral(self, line, col);
                if (expr.data == .call_expr) {
                    var new_args = ArrayList(*ASTNode).init(self.allocator);
                    try new_args.appendSlice(expr.data.call_expr.arguments);
                    try new_args.append(lambda);
                    expr.data.call_expr.arguments = try new_args.toOwnedSlice();
                }
            }
        } else if (self.match(.l_brace)) {
            const line = self.previous.line;
            const col = self.previous.column;
            const lambda = try parseLambdaLiteral(self, line, col);
            const args = try self.allocator.alloc(*ASTNode, 1);
            args[0] = lambda;
            expr = try self.createNodeAt(.{ .call_expr = .{
                .callee = expr,
                .arguments = args,
            } }, line, col);
        } else if (self.match(.dot) or self.match(.question_dot)) {
            const is_safe = self.previous.token_type == .question_dot;
            try self.consume(.identifier, "Expected property name.");
            const name = self.previous.lexeme;
            expr = try self.createNode(.{ .get_expr = .{ .object = expr, .name = name, .is_safe = is_safe } });
            if (expr.data == .get_expr and self.check(.less)) {
                const saved = self.*;
                self.suppress_errors = true;
                var type_args = ArrayList(*const ast.ASTTypeRef).init(self.allocator);
                var ok = true;
                _ = self.match(.less);
                if (self.check(.greater)) {
                    ok = false;
                } else {
                    while (true) {
                        const arg = self.parseType() catch {
                            ok = false;
                            break;
                        };
                        try type_args.append(arg);
                        if (!self.match(.comma)) break;
                    }
                }
                if (ok and self.match(.greater) and (self.check(.l_paren) or self.check(.l_brace))) {
                    self.suppress_errors = saved.suppress_errors;
                    const owned_type_args = try type_args.toOwnedSlice();
                    if (self.match(.l_paren)) {
                        expr = try self.finishCall(expr, owned_type_args);
                    } else {
                        expr = try self.createNodeAt(.{ .call_expr = .{ .callee = expr, .arguments = &.{}, .type_args = owned_type_args } }, self.previous.line, self.previous.column);
                    }
                    if (self.match(.l_brace)) {
                        const line = self.previous.line;
                        const col = self.previous.column;
                        const lambda = try parseLambdaLiteral(self, line, col);
                        if (expr.data == .call_expr) {
                            var new_args = ArrayList(*ASTNode).init(self.allocator);
                            try new_args.appendSlice(expr.data.call_expr.arguments);
                            try new_args.append(lambda);
                            expr.data.call_expr.arguments = try new_args.toOwnedSlice();
                        }
                    }
                } else {
                    self.* = saved;
                }
            }
        } else if (self.match(.bang_bang)) {
            expr = try self.createNode(.{ .unary_expr = .{ .operator = .bang_bang, .operand = expr } });
        } else if (self.match(.l_bracket)) {
            const index = try self.expression();
            try self.consume(.r_bracket, "Expected ']' after index.");
            expr = try self.createNode(.{ .index_expr = .{ .object = expr, .index = index } });
        } else {
            break;
        }
    }

    return expr;
}

pub fn finishCall(self: *Parser, callee: *ASTNode, type_args: []const *const ast.ASTTypeRef) anyerror!*ASTNode {
    const line = self.previous.line;
    const col = self.previous.column;
    var args = ArrayList(*ASTNode).init(self.allocator);
    if (!self.check(.r_paren)) {
        while (true) {
            if (self.check(.kw_for)) {
                _ = self.match(.kw_for);
                try args.append(try self.forStatement());
            } else if (self.check(.identifier)) {
                var temp_lexer = self.lexer;
                const next_tok = temp_lexer.scanToken();
                if (next_tok.token_type == .eq) {
                    const arg_line = self.current.line;
                    const arg_col = self.current.column;
                    _ = try self.consume(.identifier, "Expected argument name.");
                    const arg_name = self.previous.lexeme;
                    _ = try self.consume(.eq, "Expected '=' after argument name.");
                    const val = try self.expression();
                    const named_node = try self.createNodeAt(.{ .named_arg = .{ .name = arg_name, .value = val } }, arg_line, arg_col);
                    try args.append(named_node);
                } else {
                    try args.append(try self.expression());
                }
            } else {
                try args.append(try self.expression());
            }
            if (!self.match(.comma)) break;
        }
    }
    try self.consume(.r_paren, "Expected ')' after arguments.");
    return try self.createNodeAt(.{ .call_expr = .{ .callee = callee, .arguments = try args.toOwnedSlice(), .type_args = type_args } }, line, col);
}

fn isLambdaHeadStop(t: TokenType) bool {
    if (t == .eq) return true;
    return std.mem.startsWith(u8, @tagName(t), "kw_");
}

pub fn parseLambdaLiteral(self: *Parser, line: usize, col: usize) anyerror!*ASTNode {
    var params = ArrayList(ast.Param).init(self.allocator);
    var temp_lexer = self.lexer;
    var has_arrow = false;
    var brace_depth: usize = 0;
    // `{` was already consumed: include current token or `{}` scans past itself.
    var use_current = true;
    while (true) {
        const tok = if (use_current) self.current else temp_lexer.scanToken();
        use_current = false;
        if (tok.token_type == .eof) break;
        if (tok.token_type == .l_brace) brace_depth += 1;
        if (tok.token_type == .r_brace) {
            if (brace_depth == 0) break;
            brace_depth -= 1;
        }
        if (tok.token_type == .arrow and brace_depth == 0) {
            has_arrow = true;
            break;
        }
        if (brace_depth == 0 and isLambdaHeadStop(tok.token_type)) break;
    }

    if (has_arrow) {
        while (!self.check(.arrow) and !self.check(.eof)) {
            try self.consume(.identifier, "Expected parameter name in lambda.");
            const p_name = self.previous.lexeme;
            var p_type: ?*const ast.ASTTypeRef = null;
            if (self.match(.colon)) {
                p_type = try self.parseType();
            }
            try params.append(ast.Param{
                .name = p_name,
                .type_ref = p_type,
                .initializer = null,
            });
            if (!self.match(.comma)) break;
        }
        try self.consume(.arrow, "Expected '->' after lambda parameters.");
    }

    var body_stmts = ArrayList(*ASTNode).init(self.allocator);
    while (!self.check(.r_brace) and !self.check(.eof)) {
        try body_stmts.append(try self.declaration());
    }
    try self.consume(.r_brace, "Expected '}' at the end of lambda expression.");

    return try self.createNodeAt(.{ .lambda_expr = .{
        .params = try params.toOwnedSlice(),
        .body = try body_stmts.toOwnedSlice(),
    } }, line, col);
}

pub fn primary(self: *Parser) anyerror!*ASTNode {
    const line = self.current.line;
    const col = self.current.column;
    
    if (self.check(.kw_default)) {
        self.reportLexerError(self.current.line, self.current.column, "Syntax Error: 'default' is a reserved keyword in Eiwa.", .{});
        return error.ParseError;
    }

    if (self.match(.kw_null)) {
        return try self.createNode(.{ .null_literal = {} });
    }

    if (self.match(.kw_try)) {
        return try self.tryStatement();
    }

    if (self.match(.kw_if)) {
        try self.consume(.l_paren, "Expected '(' after 'if'.");
        const condition = try self.expression();
        try self.consume(.r_paren, "Expected ')' after condition.");
        
        var then_branch: *ASTNode = undefined;
        if (self.match(.l_brace)) {
            var stmts = ArrayList(*ASTNode).init(self.allocator);
            while (!self.check(.r_brace) and !self.check(.eof)) {
                try stmts.append(try self.declaration());
            }
            try self.consume(.r_brace, "Expected '}'.");
            then_branch = try self.createNode(.{ .block = .{ .statements = try stmts.toOwnedSlice() } });
        } else {
            const stmt = try self.declaration();
            const stmts = try self.allocator.alloc(*ASTNode, 1);
            stmts[0] = stmt;
            then_branch = try self.createNode(.{ .block = .{ .statements = stmts } });
        }
        
        var else_branch: ?*ASTNode = null;
        if (self.match(.kw_else)) {
            if (self.match(.l_brace)) {
                var stmts = ArrayList(*ASTNode).init(self.allocator);
                while (!self.check(.r_brace) and !self.check(.eof)) {
                    try stmts.append(try self.declaration());
                }
                try self.consume(.r_brace, "Expected '}'.");
                else_branch = try self.createNode(.{ .block = .{ .statements = try stmts.toOwnedSlice() } });
            } else {
                const stmt = try self.declaration();
                const stmts = try self.allocator.alloc(*ASTNode, 1);
                stmts[0] = stmt;
                else_branch = try self.createNode(.{ .block = .{ .statements = stmts } });
            }
        }
        return try self.createNodeAt(.{ .if_expr = .{ .condition = condition, .then_branch = then_branch, .else_branch = else_branch } }, line, col);
    }

    if (self.match(.kw_when)) {
        var subject: ?*ASTNode = null;
        if (self.match(.l_paren)) {
            subject = try self.expression();
            try self.consume(.r_paren, "Expected ')' after subject.");
        }

        try self.consume(.l_brace, "Expected '{' after 'when'.");

        var cases = ArrayList(ast.WhenCase).init(self.allocator);
        while (!self.check(.r_brace) and !self.check(.eof)) {
            var conds = ArrayList(*ASTNode).init(self.allocator);
            var is_else = false;

            if (self.match(.kw_else)) {
                is_else = true;
            } else {
                while (true) {
                    if (self.match(.kw_is)) {
                        const tc_line = self.previous.line;
                        const tc_col = self.previous.column;
                        const type_ref = try self.parseType();
                        const cond_node = try self.createNodeAt(.{ .is_type_cond = .{ .type_ref = type_ref, .is_not = false } }, tc_line, tc_col);
                        try conds.append(cond_node);
                    } else if (self.match(.kw_not_is)) {
                        const tc_line = self.previous.line;
                        const tc_col = self.previous.column;
                        const type_ref = try self.parseType();
                        const cond_node = try self.createNodeAt(.{ .is_type_cond = .{ .type_ref = type_ref, .is_not = true } }, tc_line, tc_col);
                        try conds.append(cond_node);
                    } else {
                        try conds.append(try self.expression());
                    }

                    if (!self.match(.comma)) break;
                }
            }

            try self.consume(.arrow, "Expected '->' after condition.");

            var body: *ASTNode = undefined;
            if (self.match(.l_brace)) {
                var stmts = ArrayList(*ASTNode).init(self.allocator);
                while (!self.check(.r_brace) and !self.check(.eof)) {
                    try stmts.append(try self.declaration());
                }
                try self.consume(.r_brace, "Expected '}' after block body.");
                body = try self.createNode(.{ .block = .{ .statements = try stmts.toOwnedSlice() } });
            } else {
                body = try self.expression();
            }

            try cases.append(ast.WhenCase{
                .conds = try conds.toOwnedSlice(),
                .body = body,
                .is_else = is_else,
            });
        }
        try self.consume(.r_brace, "Expected '}' at the end of 'when' expression.");
        return try self.createNodeAt(.{ .when_expr = .{ .subject = subject, .cases = try cases.toOwnedSlice() } }, line, col);
    }
    
    if (self.match(.bool_literal)) {
        return try self.createNodeAt(.{ .bool_literal = std.mem.eql(u8, self.previous.lexeme, "true") }, line, col);
    }
    
    if (self.match(.l_brace)) {
        return try parseLambdaLiteral(self, line, col);
    }
    
    if (self.match(.l_paren)) {
        const expr = try self.expression();
        try self.consume(.r_paren, "Expected ')' after expression.");
        return expr;
    }
    
    if (self.match(.int_literal)) {
        const value = std.fmt.parseInt(i64, self.previous.lexeme, 10) catch {
            self.reportLexerError(self.previous.line, self.previous.column, "Integer literal out of range for Int (64-bit signed, -9223372036854775808..9223372036854775807).", .{});
            return error.ParseError;
        };
        return try self.createNodeAt(.{ .int_literal = value }, line, col);
    }
    if (self.match(.double_literal)) {
        const value = try std.fmt.parseFloat(f64, self.previous.lexeme);
        return try self.createNodeAt(.{ .double_literal = value }, line, col);
    }
    if (self.match(.string_literal)) {
        const lexeme = self.previous.lexeme;
        const value = lexeme[1 .. lexeme.len - 1];
        return try parseStringLiteralOrTemplate(self, value, line, col);
    }
    if (self.match(.identifier)) {
        return try self.createNodeAt(.{ .identifier = .{
            .name = self.previous.lexeme,
            .resolved_c_name = null,
        } }, line, col);
    }
    
    if (self.match(.l_bracket)) {
        var elements = ArrayList(*ASTNode).init(self.allocator);
        var is_map = false;
        
        if (!self.check(.r_bracket)) {
            while (true) {
                const expr = try self.expression();
                if (expr.data == .binary_expr and expr.data.binary_expr.op == .kw_of) {
                    is_map = true;
                }
                try elements.append(expr);
                if (!self.match(.comma)) break;
            }
        }
        try self.consume(.r_bracket, "Expected ']' after array elements.");
        
        if (is_map) {
            return try self.createNodeAt(.{ .map_literal = .{ .elements = try elements.toOwnedSlice() } }, line, col);
        } else {
            return try self.createNodeAt(.{ .array_literal = .{ .elements = try elements.toOwnedSlice() } }, line, col);
        }
    }

    self.errorAtCurrent("Expected expression.");
    return error.ParseError;
}

fn parseStringLiteralOrTemplate(self: *Parser, raw: []const u8, line: usize, col: usize) anyerror!*ASTNode {
    var has_interpolation = false;
    var i: usize = 0;
    while (i < raw.len) : (i += 1) {
        if (raw[i] == '\\') {
            i += 1;
            continue;
        }
        if (raw[i] == '$' and i + 1 < raw.len) {
            if (raw[i + 1] == '{' or std.ascii.isAlphabetic(raw[i + 1]) or raw[i + 1] == '_') {
                has_interpolation = true;
                break;
            }
        }
    }

    if (!has_interpolation) {
        return try self.createNodeAt(.{ .string_literal = raw }, line, col);
    }

    var parts = ArrayList(*ASTNode).init(self.allocator);
    var start: usize = 0;
    var idx: usize = 0;
    while (idx < raw.len) {
        if (raw[idx] == '\\') {
            idx += 2;
            continue;
        }
        if (raw[idx] == '$' and idx + 1 < raw.len and (raw[idx + 1] == '{' or std.ascii.isAlphabetic(raw[idx + 1]) or raw[idx + 1] == '_')) {
            if (idx > start) {
                const lit_slice = raw[start..idx];
                const lit_node = try self.createNodeAt(.{ .string_literal = lit_slice }, line, col);
                try parts.append(lit_node);
            }

            if (raw[idx + 1] == '{') {
                var depth: usize = 1;
                var j: usize = idx + 2;
                var in_quote = false;
                while (j < raw.len and depth > 0) : (j += 1) {
                    if (raw[j] == '\\' and in_quote) {
                        j += 1;
                        continue;
                    }
                    if (raw[j] == '"') {
                        in_quote = !in_quote;
                        continue;
                    }
                    if (!in_quote) {
                        if (raw[j] == '{') depth += 1
                        else if (raw[j] == '}') depth -= 1;
                    }
                }
                if (depth != 0) {
                    self.errorAtCurrent("Unterminated expression inside string template.");
                    return error.ParseError;
                }
                const expr_str = raw[idx + 2 .. j - 1];
                var expr_line = line;
                var expr_col = col + idx + 3;
                var k: usize = 0;
                while (k < idx) : (k += 1) {
                    if (raw[k] == '\n') {
                        expr_line += 1;
                        expr_col = idx + 2 - k;
                    }
                }
                var sub_parser = Parser.initAt(self.allocator, expr_str, expr_line, expr_col);
                sub_parser.filename = self.filename;
                sub_parser.suppress_errors = true;
                const expr_node = sub_parser.expression() catch {
                    diagnostics.printDiagnostic(
                        self.filename,
                        expr_line,
                        expr_col,
                        .err,
                        "Expected expression inside string template '${{{s}}}'",
                        .{expr_str},
                        self.lexer.source,
                        "Escape a literal dollar with `\\$` (e.g. `\\${{...}}`)",
                    );
                    self.had_error = true;
                    return error.ParseError;
                };
                try parts.append(expr_node);

                idx = j;
                start = j;
            } else {
                var j: usize = idx + 1;
                while (j < raw.len and (std.ascii.isAlphanumeric(raw[j]) or raw[j] == '_')) : (j += 1) {}
                const ident_name = raw[idx + 1 .. j];
                var ident_line = line;
                var ident_col = col + idx + 2;
                var k2: usize = 0;
                while (k2 < idx) : (k2 += 1) {
                    if (raw[k2] == '\n') {
                        ident_line += 1;
                        ident_col = idx + 1 - k2;
                    }
                }
                const ident_node = try self.createNodeAt(.{ .identifier = .{
                    .name = ident_name,
                    .resolved_c_name = null,
                } }, ident_line, ident_col);
                try parts.append(ident_node);

                idx = j;
                start = j;
            }
        } else {
            idx += 1;
        }
    }

    if (start < raw.len) {
        const trailing = raw[start..raw.len];
        const trailing_node = try self.createNodeAt(.{ .string_literal = trailing }, line, col);
        try parts.append(trailing_node);
    }

    return try self.createNodeAt(.{ .string_template = .{
        .parts = try parts.toOwnedSlice(),
    } }, line, col);
}

