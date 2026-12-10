#!/usr/bin/env python3
"""Embed the exact native shared GLSL, uniform defaults and material profiles.

Release packages contain this output; building C does not need Python or JSON.
Run again only after changing shared/.
"""
import json
import hashlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SHARED = ROOT / "shared"
DESTINATION = ROOT / "c/generated/prism_resources.h"

def c_string(value):
    return json.dumps(value, ensure_ascii=True)

def floats(values):
    return ",".join(f"{float(v):.9g}" + ("f" if "." in f"{float(v):.9g}" or "e" in f"{float(v):.9g}" else ".0f") for v in values)

def main():
    uniforms = json.loads((SHARED / "uniform_layout.json").read_text())["uniforms"]
    profiles = json.loads((SHARED / "profiles.json").read_text())
    materials = json.loads((SHARED / "materials.json").read_text())["defaults"]
    defaults = ["/* Generated from shared/materials.json; do not hand-edit. */",
                "#ifndef PG_MATERIAL_DEFAULTS_H", "#define PG_MATERIAL_DEFAULTS_H"]
    for name in ("refraction", "dispersion", "roughness", "depth"):
        defaults.append(f"#define PG_DEFAULT_{name.upper()} {floats([materials[name]])}")
    (DESTINATION.parent / "prism_material_defaults.h").write_text("\n".join([*defaults, "#endif", ""]))
    fields = {"depth":1,"reflection":1,"scattering":.012,"edge":.24,"motion":1,
              "thin":0,"interior":0,"opacity":1,"identity":0,"tint":0,"crown":0,
              "rear":0,"heightRatio":.23,"shoulderRatio":.48,"crownStrength":.26,"rearRatio":.12}
    text = ["/* Generated from Shared; do not hand-edit. */", "#ifndef PG_RESOURCES_H", "#define PG_RESOURCES_H"]
    hashes = {}
    for relative in ("materials.json", "profiles.json", "uniform_layout.json"):
        hashes[relative] = hashlib.sha256((SHARED/relative).read_bytes()).hexdigest()
    for variable, relative in (("pg_vertex_source","shaders/prism.vert"),("pg_fragment_source","shaders/prism.frag"),("pg_copy_vertex","shaders/copy.vert"),("pg_copy_fragment","shaders/copy.frag")):
        data=(SHARED/relative).read_text(); hashes[relative]=hashlib.sha256(data.encode()).hexdigest()
        text += [f"static const char {variable}[] =", *[c_string(line + "\n") for line in data.splitlines()], ";"]
    text += ["enum {" + ",".join("PG_U_"+u["name"] for u in uniforms)+",PG_U_COUNT};"]
    text += ["static const char *const pg_uniform_names[PG_U_COUNT] = {" + ",".join(c_string(u["name"]) for u in uniforms) + "};"]
    text += ["static const unsigned char pg_uniform_sizes[PG_U_COUNT] = {" + ",".join(str({"float":1,"vec2":2,"vec3":3,"vec4":4}[u["type"]]) for u in uniforms) + "};"]
    text += ["static const float pg_uniform_defaults[PG_U_COUNT][4] = {" + ",".join("{"+floats(u["default"])+"}" for u in uniforms) + "};"]
    text += ["typedef struct { const char *name; float " + ",".join(fields) + "; } pg_profile;"]
    text += ["static const pg_profile pg_profiles[] = {", *["{"+c_string(name)+","+floats([profile.get(k,default) for k,default in fields.items()])+"}," for name,profile in profiles.items()], "};", "#define PG_PROFILE_COUNT (sizeof(pg_profiles)/sizeof(pg_profiles[0]))", "#endif"]
    DESTINATION.write_text("\n".join(text)+"\n")
    (DESTINATION.parent/"resources_manifest.json").write_text(json.dumps({"version":"2.4.0","uniform_count":len(uniforms),"profiles":len(profiles),"sources":hashes},indent=2)+"\n")
    print(f"{DESTINATION}: {len(uniforms)} uniforms, {len(profiles)} profiles")

if __name__ == "__main__": main()
