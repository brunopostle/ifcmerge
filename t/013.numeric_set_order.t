#!/usr/bin/perl

# Regression test for the order of merged unordered sets of step IDs. The
# merged set is written in numeric order, matching applications that sort sets
# on save, so the merge result is not rewritten by the next save.

use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);

my $ifcmerge = './ifcmerge';
die "ifcmerge script not found at $ifcmerge" unless -f $ifcmerge;

my $test_dir = tempdir(CLEANUP => 1);

# #1-#120 are spare entities that the set can refer to, #200 is under test
sub write_ifc {
    my ($name, $set) = @_;
    open my $fh, '>', "$test_dir/$name" or die "cannot write $name: $!";
    print $fh "ISO-10303-21;\nHEADER;\nFILE_DESCRIPTION((''),'2;1');\nFILE_NAME('','',(''),(''),'','','');\nFILE_SCHEMA(('IFC4'));\nENDSEC;\nDATA;\n";
    print $fh "#$_=IFCWALL('$_',\$,\$,\$,\$,\$,\$,\$,\$);\n" for 1 .. 120;
    print $fh "#200=IFCRELAGGREGATES('0abc',\$,\$,\$,#1,$set);\n";
    print $fh "ENDSEC;\nEND-ISO-10303-21;\n";
    close $fh;
}

sub merged_record {
    my $merged = "$test_dir/merged.ifc";
    unlink $merged;
    system("$ifcmerge $test_dir/base.ifc $test_dir/local.ifc $test_dir/remote.ifc $merged >/dev/null 2>&1");
    is($? >> 8, 0, 'Merge succeeds');
    open my $fh, '<', $merged or return;
    my ($record) = grep { /^#200=/ } <$fh>;
    close $fh;
    return $record;
}

# IDs of differing digit counts, where lexical and numeric order differ
write_ifc('base.ifc', '(#9,#10,#100)');
write_ifc('local.ifc', '(#2,#9,#10,#100)');
write_ifc('remote.ifc', '(#9,#10,#20,#100,#110)');

is(merged_record(), "#200=IFCRELAGGREGATES('0abc',\$,\$,\$,#1,(#2,#9,#10,#20,#100,#110));\n",
   'Merged set is in numeric order');

# both sides remove members
write_ifc('base.ifc', '(#3,#11,#40,#105)');
write_ifc('local.ifc', '(#3,#40,#105)');
write_ifc('remote.ifc', '(#3,#11,#40,#5)');

is(merged_record(), "#200=IFCRELAGGREGATES('0abc',\$,\$,\$,#1,(#3,#5,#40));\n",
   'Merged set with removals is in numeric order');

done_testing();
