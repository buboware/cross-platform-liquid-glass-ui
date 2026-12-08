"""Refresh Metal/shader resources from ../shared."""
from pathlib import Path
from shutil import copyfile

root = Path(__file__).resolve().parents[2]
destination = root / "swift/Sources/PrismGlass/Resources"
sources = {
    "shaders/prism.metal": "prism.metal",
    "uniform_layout.json": "uniform_layout.json",
    "materials.json": "materials.json",
    "contract.json": "contract.json",
    "assets/garden.png": "garden.png",
}
destination.mkdir(parents=True, exist_ok=True)
for source, name in sources.items():
    copyfile(root / "shared" / source, destination / name)
    print(name)
