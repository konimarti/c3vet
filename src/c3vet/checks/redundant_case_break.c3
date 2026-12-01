<*
 `redundant-case-break`: an unlabelled `break;` ending a `case` or `default`
 body that has other statements.

 A C3 case with a body never falls through, so the jump does nothing. A lone
 `break;` is needed: without it the case is empty and falls through.
 `$switch` arms are skipped, as a `break` there leaves an enclosing statement.
*>
module c3vet;

import c3::parser;
import std::core::mem::alloc;

const Check REDUNDANT_CASE_BREAK = {
	.name          = "redundant-case-break",
	.doc           = "A trailing break in a case that has other statements.",
	.tier          = Tier.SYNTAX,
	.default_on    = false,
	.skip_on_error = true,
	.visit         = &visit_redundant_case_break,
	.make_state    = &make_redundant_case_break_state,
};

struct RedundantCaseBreakWalker
{
	Ctx*  ctx;
	Unit* unit;
}

fn any make_redundant_case_break_state(Ctx* ctx, Unit* u, Allocator a) @local
	=> alloc::new(a, RedundantCaseBreakWalker, { .ctx = ctx, .unit = u });

fn bool visit_redundant_case_break(Ast* ast, NodeId id, any ctx) @local
{
	RedundantCaseBreakWalker* w = (RedundantCaseBreakWalker*)ctx;
	// match on the switch, not on CASE: `$switch` arms are CASE nodes too
	if (ast.kind(id) != NodeKind.SWITCH) return true;

	foreach (i, arm : ast.children(id))
	{
		// child 0 is the subject
		if (i == 0) continue;
		Node* n = ast.node(arm);
		if (n.kind != NodeKind.CASE && n.kind != NodeKind.DEFAULT) continue;
		NodeId body = n.kind == NodeKind.CASE ? n.rhs : n.lhs;
		if (body == parser::NONE || ast.kind(body) != NodeKind.BLOCK) continue;
		NodeId[] stmts = ast.children(body);
		if (stmts.len < 2) continue;
		NodeId last = stmts[stmts.len - 1];
		// a labelled break may leave an outer statement
		if (ast.kind(last) != NodeKind.BREAK
			|| ast.node(last).lhs != parser::NONE)
		{
			continue;
		}
		w.ctx.report(w.unit, last, "redundant-case-break",
			"`break;` at the end of a case is redundant -- a case with a body does not fall through, so remove it");
	}
	return true;
}
