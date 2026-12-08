"""python3 compose.py -o screen.html selection adjustment --markup custom.html"""
from argparse import ArgumentParser
from pathlib import Path
import json

root = Path(__file__).resolve().parent
parser = ArgumentParser(description="Build a portable single-file Prism screen")
parser.add_argument("groups", nargs="*", help="group names listed in components.json")
parser.add_argument("-o", "--output", type=Path, required=True)
parser.add_argument("--markup", type=Path, help="additional application-owned HTML")
args = parser.parse_args()
names = json.loads((root/"components.json").read_text())
if len(set(args.groups)) != len(args.groups) or any(group not in names for group in args.groups):
    parser.error("Expected distinct group names from components.json")
parts = [(root/"components"/(name+".html")).read_text("utf-8") for name in args.groups]
if args.markup:
    parts.append(args.markup.read_text("utf-8"))
shell = (root/"shell.html").read_text("utf-8")
args.output.write_text(shell.replace("<!-- PRISM_CONTENT -->", "\n".join(parts), 1), "utf-8")
