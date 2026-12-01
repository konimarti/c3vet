module testdata_redundant_case_break;

fn void work()
{}

fn void trailing(int x)
{
	switch (x)
	{
		case 1:
			work();
			break; // want "redundant"
		case 2:
			break; // no diagnostic expected: without it, case 2 falls through
		case 3:
			if (x > 0)
			{
				break; // no diagnostic expected: leaves the switch early
			}
			work();
		case 4:
			{
				work();
				break; // no diagnostic expected: not directly in the case body
			}
		case 5:
		default:
			work();
			break; // want "redundant"
	}
}

fn void without_subject(int x)
{
	switch
	{
		case x > 0:
			work();
			break; // want "redundant"
		default:
			break; // no diagnostic expected
	}
}

fn void in_loop(int x)
{
	while OUTER: (true)
	{
		switch (x)
		{
			case 1:
				work();
				break OUTER; // no diagnostic expected: leaves the loop
			case 2:
				switch (x)
				{
					default:
						work();
						break; // want "redundant"
				}
		}
	}
}

macro void compile_time_switch($n)
{
	for (int i = 0; i < 3; i++)
	{
		$switch $n:
			$case 1:
				work();
				break; // no diagnostic expected: leaves the for loop
			$default:
				work();
				break; // no diagnostic expected
		$endswitch
	}
}
