#!/usr/bin/env python3
"""Generate the table of SET attributes used by ifcmerge.

Lists, for every instantiable entity, the 1-based positions of attributes that
are a SET of entity references in every schema the entity appears in (IFC2X3,
IFC4, IFC4X3_ADD2). An attribute that is a SET in one schema but a LIST or a
single value in another (e.g. IfcRelNests.RelatedObjects) is left out, so it is
treated as ordered.

Usage: python3 tools/set_attributes.py > set_attributes.txt
then replace the table between the markers in ifcmerge with the output.
"""

import ifcopenshell.ifcopenshell_wrapper as w

SCHEMAS = ["IFC2X3", "IFC4", "IFC4X3_ADD2"]


def resolve(t):
    while isinstance(t, w.named_type):
        t = t.declared_type()
    while isinstance(t, w.type_declaration):
        t = t.declared_type()
    return t


def kind(attribute):
    t = resolve(attribute.type_of_attribute())
    if not isinstance(t, w.aggregation_type):
        return "single"
    k = t.type_of_aggregation_string()
    if k == "set":
        element = t.type_of_element()
        while isinstance(element, w.named_type):
            element = element.declared_type()
        if not isinstance(element, (w.entity, w.select_type)):
            return "set of values"
    return k


kinds = {}
for name in SCHEMAS:
    for entity in w.schema_by_name(name).entities():
        if entity.is_abstract():
            continue
        for index, attribute in enumerate(entity.all_attributes(), 1):
            kinds.setdefault((entity.name().upper(), index), set()).add(kind(attribute))

by_index = {}
for (entity, index), found in kinds.items():
    if found == {"set"}:
        by_index.setdefault(index, []).append(entity)

for index in sorted(by_index):
    entities = sorted(by_index[index])
    lines = []
    line = ""
    for entity in entities:
        if len(line) + len(entity) > 70:
            lines.append(line.rstrip())
            line = ""
        line += entity + " "
    lines.append(line.rstrip())
    print(f"    {index} => [qw(")
    for line in lines:
        print(f"        {line}")
    print("    )],")
