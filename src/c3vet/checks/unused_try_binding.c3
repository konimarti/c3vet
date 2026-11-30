<* Warn when a try binding is never used in its condition or branch. *>
module c3vet;

import c3::parser;
import std::collections::list;
import std::core::mem::alloc;

const Check UNUSED_TRY_BINDING = {
	.name          = "unused-try-binding",
	.doc           = "a try binding is never read in its condition or branch",
	.tier          = Tier.LOCAL,
	.default_on    = true,
	.skip_on_error = true,
	.visit         = &visit_unused_try_binding,
	.make_state    = &make_unused_try_binding_state,
};

struct UnusedTryBindingWalker
{
	Ctx* ctx;
	Unit* unit;
}

fn any make_unused_try_binding_state(Ctx* ctx, Unit* u, Allocator a) @local
	=> alloc::new(a, UnusedTryBindingWalker, { .ctx = ctx, .unit = u });

fn bool visit_unused_try_binding(Ast* ast, NodeId id, any context) @local
{
	UnusedTryBindingWalker* w = (UnusedTryBindingWalker*)context;
	if (ast.kind(id) != NodeKind.IF) return true;
	NodeId[] kids = ast.children(id);
	if (kids.len < 2 || kids[0] == parser::NONE) return true;
	// `try a = x && a > 0 && try b = y` is a left-deep `&&` chain: walk it
	// right to left, keeping the operands that can read an earlier binding.
	List{NodeId} later;
	later.tinit();
	NodeId chain = kids[0];
	while (chain != parser::NONE)
	{
		NodeId operand = chain;
		chain = parser::NONE;
		if (ast.kind(operand) == NodeKind.BINARY
			&& w.unit.toks().type_at(ast.node(operand).tok) == AND)
		{
			chain = ast.node(operand).lhs;
			operand = ast.node(operand).rhs;
		}
		check_try_binding(w, ast, id, operand, kids[1], later.array_view());
		later.push(operand);
	}
	return true;
}

fn void check_try_binding(UnusedTryBindingWalker* w, Ast* ast, NodeId if_stmt,
	NodeId operand, NodeId body, NodeId[] later) @local
{
	if (operand == parser::NONE || ast.kind(operand) != NodeKind.TRY_EXPR)
	{
		return;
	}
	NodeId binding = ast.node(operand).lhs;
	if (binding == parser::NONE || ast.kind(binding) != NodeKind.VAR_DECL)
	{
		return;
	}
	String name = w.unit.toks().text_at(ast.node(binding).tok);
	if (c3vet::is_read(ast, w.unit.toks(), body, name)) return;
	foreach (l : later) if (c3vet::is_read(ast, w.unit.toks(), l, name)) return;
	w.ctx.report(w.unit, if_stmt, UNUSED_TRY_BINDING.name,
		"try binding '%s' is never read -- use the binding, or drop it if the value isn't needed",
		name);
}
