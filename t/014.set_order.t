#!/usr/bin/perl

# Regression tests for SETs of step IDs whose members were only reordered. The
# members of a SET are unordered, so an application that writes them in a
# different order (IfcOpenShell may sort them on save) has not changed them.
# Such a reordering must not conflict with a real change made on the other
# side. Ordered LISTs are still compared in order.

use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use JSON::PP;

my $ifcmerge = './ifcmerge';
die "ifcmerge script not found at $ifcmerge" unless -f $ifcmerge;

my $test_dir = tempdir(CLEANUP => 1);

# #1-#9 are spare entities that lists can refer to, #10 is the entity under
# test, or is left out when $record is undef
sub write_ifc {
    my ($name, $record) = @_;
    open my $fh, '>', "$test_dir/$name" or die "cannot write $name: $!";
    print $fh "ISO-10303-21;\nHEADER;\nFILE_DESCRIPTION((''),'2;1');\nFILE_NAME('','',(''),(''),'','','');\nFILE_SCHEMA(('IFC4'));\nENDSEC;\nDATA;\n";
    print $fh "#$_=IFCCARTESIANPOINT(($_.,0.));\n" for 1 .. 9;
    print $fh "#10=$record;\n" if defined $record;
    print $fh "ENDSEC;\nEND-ISO-10303-21;\n";
    close $fh;
}

sub merge {
    my ($base, $local, $remote, $flag) = @_;
    write_ifc('base.ifc', $base);
    write_ifc('local.ifc', $local);
    write_ifc('remote.ifc', $remote);
    my $merged = "$test_dir/merged.ifc";
    unlink $merged;
    my $output = `$ifcmerge @{[$flag // '']} $test_dir/base.ifc $test_dir/local.ifc $test_dir/remote.ifc $merged 2>&1`;
    my $exit_code = $? >> 8;
    my ($record) = (-f $merged) ? do { open my $fh, '<', $merged; grep { /^#10=/ } <$fh> } : ();
    my ($json) = $output =~ /(\{.*\})/s;
    my $conflicts = $json ? decode_json($json)->{conflicts} : [];
    return { exit_code => $exit_code, record => $record, conflicts => $conflicts };
}

my $rep = "IFCSHAPEREPRESENTATION(#9,'Body','%s',%s)";
sub rep { sprintf($rep, @_) }

# ============================================================================
# A SET reordered on one side and changed on the other takes the change
# ============================================================================

for my $flag ('', '--prioritise-local') {
    my $label = $flag || 'default';
    # remote replaces #2 with #5 in a SET that local only sorted
    my $result = merge(rep('Tessellation', '(#3,#1,#2)'), rep('Tessellation', '(#1,#2,#3)'),
                       rep('Tessellation', '(#3,#1,#5)'), $flag);
    is($result->{exit_code}, 0, "Reordered and changed SET merges ($label)");
    is($result->{record}, '#10=' . rep('Tessellation', '(#3,#1,#5)') . ";\n", "Change is kept ($label)");

    # local replaces #2 with #5, remote only sorted
    $result = merge(rep('Tessellation', '(#3,#1,#2)'), rep('Tessellation', '(#3,#1,#5)'),
                    rep('Tessellation', '(#1,#2,#3)'), $flag);
    is($result->{exit_code}, 0, "Changed and reordered SET merges ($label)");
    is($result->{record}, '#10=' . rep('Tessellation', '(#3,#1,#5)') . ";\n", "Change is kept ($label)");
}

# both sides sort a SET that was unsorted in base, one side also changes it
{
    my $result = merge(rep('Tessellation', '(#3,#1,#2)'), rep('Tessellation', '(#1,#2,#3)'),
                       rep('Tessellation', '(#1,#3,#5)'));
    is($result->{exit_code}, 0, 'Sorted on both sides and changed on one merges');
    is($result->{record}, '#10=' . rep('Tessellation', '(#1,#3,#5)') . ";\n", 'Change is kept');
}

# both sides change the entity: local sorts the SET and changes another
# attribute, remote changes the SET
{
    my $result = merge(rep('Tessellation', '(#3,#1,#2)'), rep('Brep', '(#1,#2,#3)'),
                       rep('Tessellation', '(#3,#1,#5)'));
    is($result->{exit_code}, 0, 'Attribute merge with a reordered SET succeeds');
    is($result->{record}, '#10=' . rep('Brep', '(#3,#1,#5)') . ";\n", 'Both changes are kept');
}

# a SET only reordered is not a change, base is kept
{
    my $result = merge(rep('Tessellation', '(#3,#1,#2)'), rep('Tessellation', '(#1,#2,#3)'),
                       rep('Tessellation', '(#2,#3,#1)'));
    is($result->{exit_code}, 0, 'SET reordered on both sides merges');
    is($result->{record}, '#10=' . rep('Tessellation', '(#3,#1,#2)') . ";\n", 'Base is kept');
}

# a real change on both sides still conflicts
{
    my $result = merge(rep('Tessellation', '(#3,#1,#2)'), rep('Tessellation', '(#1,#2,#3,#4)'),
                       rep('Tessellation', '(#3,#1,#5)'));
    is($result->{exit_code}, 1, 'SET changed on both sides still conflicts');
    is($result->{conflicts}->[0]->{type}, 'attribute_conflict', 'Conflict is attribute_conflict');
}

# ============================================================================
# An entity deleted on one side and only reordered on the other is deleted
# ============================================================================

for my $case (['IfcPropertySet', "IFCPROPERTYSET('0abc',\$,'Pset',\$,%s)"],
              ['IfcRelAggregates', "IFCRELAGGREGATES('0abc',\$,\$,\$,#9,%s)"],
              ['IfcShapeRepresentation', $rep =~ s/%s/Tessellation/r]) {
    my ($desc, $template) = @$case;
    for my $deleted ('local', 'remote') {
        my $sorted = sprintf($template, '(#1,#2,#3)');
        my $result = merge(sprintf($template, '(#3,#1,#2)'),
                           $deleted eq 'local' ? (undef, $sorted) : ($sorted, undef));
        is($result->{exit_code}, 0, "Deleted in $deleted and reordered merges ($desc)");
        ok(!defined $result->{record}, "Entity is deleted ($desc, deleted in $deleted)");
    }
}

# ============================================================================
# Ordered LISTs are still compared in order
# ============================================================================

for my $case (['IfcPolyline points', "IFCPOLYLINE(%s)"],
              ['IfcMaterialLayerSet layers', "IFCMATERIALLAYERSET(%s,'Wall',\$)"],
              # a SET in IFC2X3, but a LIST in IFC4 and later
              ['IfcRelNests related objects', "IFCRELNESTS('0abc',\$,\$,\$,#9,%s)"]) {
    my ($desc, $template) = @$case;
    # local reverses the list, remote replaces a member
    my $result = merge(sprintf($template, '(#1,#2,#3)'), sprintf($template, '(#3,#2,#1)'),
                       sprintf($template, '(#1,#5,#3)'));
    is($result->{exit_code}, 1, "Reordered and changed LIST conflicts ($desc)");
    is($result->{conflicts}->[0]->{type}, 'attribute_conflict', "Conflict is attribute_conflict ($desc)");

    # a reorder on one side alone is kept
    $result = merge(sprintf($template, '(#1,#2,#3)'), sprintf($template, '(#3,#2,#1)'),
                    sprintf($template, '(#1,#2,#3)'));
    is($result->{record}, '#10=' . sprintf($template, '(#3,#2,#1)') . ";\n", "LIST reorder is kept ($desc)");
}

done_testing();
