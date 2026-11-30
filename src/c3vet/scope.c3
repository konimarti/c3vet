<*
 Per-function scope map -- every parameter and local, with its
 *declared* type only. No inference: a local with no explicit type
 (`var x = ...`) is recorded with `type = NONE`, and a check that needs a
 type simply finds nothing to match, which is the correct, conservative
 answer for a "false positives not acceptable" check.

 Built once per `Unit` when some enabled check is `Tier.LOCAL` or above, and
 shared by every such check; see `Unit.scopes`.
*>
module c3vet;

import c3::lexer;
import c3::parser;
import std::collections::list;
import std::collections::map;

<* One parameter or local: its own node, name, and declared type (or NONE). *>
struct LocalDecl
{
	NodeId decl;
	String name;
	NodeId type;
}

<* Every function's parameters and locals, keyed by the owning `FN_DECL`. *>
struct Scopes
{
	HashMap{NodeId, LocalDecl[]} by_fn;
}

fn void Scopes.init(&self, Allocator a)
{
	self.by_fn.init(a);
}

<* Every parameter/local declared directly in `fn` (a `FN_DECL` id), in declaration order. Empty if `fn` is unknown or has none. *>
fn LocalDecl[] Scopes.locals_in(&self, NodeId fn_decl)
{
	LocalDecl[]? found = self.by_fn.get(fn_decl);
	if (catch found) return {};
	return found;
}

<*
 The declared type of `name` within `fn`, or `NONE` when not found *or*
 declared more than once in that function (shadowing is rare enough that
 staying quiet on it is the safer default than guessing which one a given
 use site means).
*>
fn NodeId Scopes.declared_type(&self, NodeId fn_decl, String name)
{
	NodeId found = parser::NONE;
	bool seen = false;
	foreach (d : self.locals_in(fn_decl))
	{
		if (d.name != name) continue;
		if (seen) return parser::NONE;
		found = d.type;
		seen = true;
	}
	return found;
}

<* Build a `Scopes` by walking every `FN_DECL` in `ast`, once. *>
fn Scopes build_scopes(Ast* ast, TokenList* toks, Allocator a)
{
	Scopes s;
	s.init(a);
	collect_fn_scopes(ast, toks, ast.root, a, &s);
	return s;
}

fn void collect_fn_scopes(Ast* ast, TokenList* toks, NodeId id, Allocator a,
	Scopes* s) @local
{
	if (id == parser::NONE) return;
	Node* n = ast.node(id);
	if (n.kind == NodeKind.FN_DECL || n.kind == NodeKind.MACRO_DECL)
	{
		List{LocalDecl} locals;
		locals.init(a);
		collect_params(ast, toks, n.lhs, &locals);
		collect_locals(ast, toks, n.rhs, &locals);
		s.by_fn.set(id, locals.to_array(a));
		return;
	}
	if (n.kind.is_list_bearing())
	{
		foreach (c : ast.children(id)) collect_fn_scopes(ast, toks, c, a, s);
	}
	else
	{
		collect_fn_scopes(ast, toks, n.lhs, a, s);
		collect_fn_scopes(ast, toks, n.rhs, a, s);
	}
}

<* `sig` is a `SIGNATURE` id (or NONE, for a signature-less declaration). *>
fn void collect_params(Ast* ast,
	TokenList* toks, NodeId sig, List{LocalDecl}* locals) @local
{
	if (sig == parser::NONE || ast.kind(sig) != NodeKind.SIGNATURE) return;
	foreach (c : ast.children(sig))
	{
		if (ast.kind(c) != NodeKind.PARAM) continue;
		Node* p = ast.node(c);
		if (toks.type_at(p.tok) != IDENT && toks.type_at(p.tok) != CT_IDENT)
		{
			continue;
		}
		NodeId[] pkids = ast.children(c);
		NodeId type = pkids.len ? pkids[0] : parser::NONE;
		locals.push({ .decl = c, .name = toks.text_at(p.tok), .type = type });
	}
}

<* Walk a function body collecting every `VAR_DECL`, `foreach` variable and macro body parameter, never descending into a nested `FN_DECL`/`MACRO_DECL`/`LAMBDA` (those get their own scope). *>
fn void collect_locals(Ast* ast,
	TokenList* toks, NodeId id, List{LocalDecl}* locals) @local
{
	if (id == parser::NONE) return;
	Node* n = ast.node(id);
	if (n.kind == NodeKind.FN_DECL || n.kind == NodeKind.MACRO_DECL
		|| n.kind == NodeKind.LAMBDA)
	{
		return;
	}
	if (n.kind == NodeKind.VAR_DECL)
	{
		locals.push({
			.decl = id, .name = toks.text_at(n.tok),
			.type = var_decl_type(ast, toks, id)
		});
	}
	if (n.kind == NodeKind.FOREACH || n.kind == NodeKind.FOREACH_R)
	{
		// children: collection, body, variable...
		foreach (v : ast.children(id)[2..])
		{
			Node* vn = ast.node(v);
			locals.push({
				.decl = v, .name = toks.text_at(vn.tok),
				.type = vn.lhs
			});
		}
	}
	if (n.kind == NodeKind.CALL)
	{
		// a PARAM child is a trailing body parameter: `@each(xs; x)`
		foreach (c : ast.children(id))
		{
			if (ast.kind(c) != NodeKind.PARAM) continue;
			NodeId[] pkids = ast.children(c);
			locals.push({
				.decl = c, .name = toks.text_at(ast.node(c).tok),
				.type = pkids.len ? pkids[0] : parser::NONE
			});
		}
	}
	if (n.kind.is_list_bearing())
	{
		foreach (c : ast.children(id)) collect_locals(ast, toks, c, locals);
	}
	else
	{
		collect_locals(ast, toks, n.lhs, locals);
		collect_locals(ast, toks, n.rhs, locals);
	}
}

<*
 The VAR_DECL carrying the type and storage class of the VAR_DECL `id`: `id`
 itself, or for a later declarator (`b` in `int a, b;`) the first one.
*>
fn NodeId first_declarator(Ast* ast, TokenList* toks, NodeId id)
{
	Node* n = ast.node(id);
	if (n.lhs != parser::NONE || n.first_tok != n.tok || n.tok == 0
		|| toks.type_at(n.tok - 1) != COMMA)
	{
		return id;
	}
	// The parser adds the declarators in order, one ',' apart.
	for (NodeId i = id - 1; i > parser::NONE; i--)
	{
		Node* prev = ast.node(i);
		if (prev.kind == NodeKind.VAR_DECL && prev.last_tok + 2 == n.first_tok)
		{
			return c3vet::first_declarator(ast, toks, i);
		}
	}
	return id;
}

<* The declared type of the VAR_DECL `id`, or NONE for an inferred one. *>
fn NodeId var_decl_type(Ast* ast, TokenList* toks, NodeId id)
	=> ast.node(c3vet::first_declarator(ast, toks, id)).lhs;

<*
 True when some `IDENT` spelling `name` is reachable anywhere in `id`'s
 subtree.

 Does not distinguish a read from a write (`err = other;` counts as "used"),
 which is the conservative direction for an unused-binding check: it would
 rather miss a genuine non-use than flag a binding that is, in fact, touched.
*>
fn bool is_read(Ast* ast, TokenList* toks, NodeId id, String name)
{
	if (id == parser::NONE) return false;
	Node* n = ast.node(id);
	if (n.kind == NodeKind.IDENT && toks.text_at(n.tok) == name) return true;
	if (n.kind.is_list_bearing())
	{
		foreach (c : ast.children(id)) if (is_read(ast, toks, c, name))
		{
			return true;
		}
		return false;
	}
	return is_read(ast, toks, n.lhs, name) || is_read(ast, toks, n.rhs, name);
}
