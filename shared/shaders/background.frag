#version 150
uniform sampler2D uBackdrop;
in vec2 vUV;
out vec4 prismFragmentColor;
void main(){prismFragmentColor=texture(uBackdrop,vUV);}
