
    attribute vec2 aPosition;
    uniform vec2 uViewport;
    uniform vec4 uRect;
    uniform float uPadding;
    uniform float uPatchPass;
    uniform vec4 uPatchRect;
    varying vec2 vScreen;
    varying vec2 vLocal;
    void main() {
      vec2 size = uRect.zw + uPadding * 2.;
      vec2 pixel = uRect.xy - uPadding + aPosition * size;
      vScreen = pixel;
      vLocal = (aPosition - .5) * size;
      vec2 projected=uPatchPass>.5?(pixel-uPatchRect.xy)/uPatchRect.zw:pixel/uViewport;
      gl_Position = vec4(projected.x * 2. - 1., 1. - projected.y * 2., 0., 1.);
    }