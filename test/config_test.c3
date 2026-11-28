module c3vet::config_test @test;

import c3vet;
import std::io;
import std::collections::list;

fn void project_source_dirs_reads_sources_and_targets_but_not_test_sources()
{
	Path root = path::temp_directory(tmem)!!.tappend("c3vet_project_dirs")!!;
	if (path::exists(root)) (void)path::rmtree(root);
	path::mkdir(root, true)!!;
	defer (void)path::rmtree(root);
	String dir = (String)root;

	file::save(string::tformat("%s/project.json", dir),
		`{
			"sources": [ "src/a/**" ],
			"test-sources": [ "test/**" ],
			"targets": { "x": { "sources": [ "src/b/**" ] } }
		}`)!!;

	List{String} dirs;
	dirs.tinit();
	c3vet::project_source_dirs(&dirs, dir);

	assert(dirs.len() == 2, "got %d: %s", dirs.len(), dirs);
	assert(dirs.contains("src/a"), "got %s", dirs);
	assert(dirs.contains("src/b"), "got %s", dirs);
}

fn void enable_all_runs_every_check_but_disable_still_wins()
{
	CheckFn noop = fn void(Ctx* ctx, Unit* u) {};
	Check off = { .name = "zz-off", .default_on = false, .run = noop };
	Check on = { .name = "zz-on", .default_on = true, .run = noop };

	Config cfg;
	cfg.init(tmem);
	assert(!cfg.runs(off) && cfg.runs(on));

	cfg.enable_all = true;
	assert(cfg.runs(off) && cfg.runs(on));

	cfg.disabled.push("zz-off");
	assert(!cfg.runs(off) && cfg.runs(on), "--disable must beat --enable-all");
}
