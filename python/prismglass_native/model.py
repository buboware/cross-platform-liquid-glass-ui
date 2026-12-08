"""Native, renderer-independent surface descriptions. Coordinates are Qt logical pixels."""
from dataclasses import dataclass, field
from PyQt6.QtCore import QRectF

@dataclass
class Surface:
    rect: QRectF
    radius: float = 20.0
    profile: str = "control"
    material: str = "clear"
    opacity: float = 1.0
    press: float = 0.0
    active: float = 0.0
    touch: tuple[float, float] = (.5, .5)
    shape: str = "rounded"
    progress: float = 0.0
    veil: bool = False
    fill: float = 0.0
    phase: float = 0.0
    impulse: float = 0.0
    velocity: tuple[float, float] = (0.0, 0.0)
    tilt: tuple[float, float] = (0.0, 0.0)
    corner_integration: float = .28
    nested: bool = False
    tint: tuple[float, float, float] = (.82, .84, .87)
    shape_power: tuple[float, float] = (2.0, 2.0)
    veil_strength: float = 1.3
    depth_scale: float = 1.0
    reduced_motion: bool = False

@dataclass
class DrawSurface:
    surface: Surface
    rect: QRectF
    clip: QRectF
    key: tuple[int, int]
    parent_key: tuple[int, int] | None = None

MATERIAL_DEFAULTS = {"refraction":1.2,"dispersion":.58,"roughness":.23,"depth":1.1,"quality":"auto"}
