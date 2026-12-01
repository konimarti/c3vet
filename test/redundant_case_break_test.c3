module c3vet::redundant_case_break_test @test;

import c3vet;
import c3vet::testdata;

fn void redundant_case_break()
{
	testdata::verify_check(c3vet::REDUNDANT_CASE_BREAK,
		"testdata/redundant-case-break.c3");
}
