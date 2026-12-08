#version 150
in vec2 aPosition;
out vec2 vUV;
void main(){vUV=aPosition;gl_Position=vec4(aPosition.x*2.-1.,1.-aPosition.y*2.,0.,1.);}
