#version 150
uniform sampler2D image;uniform float flipY;uniform vec2 texel;in vec2 uv;out vec4 color;
void main(){vec2 p=vec2(uv.x,mix(uv.y,1.-uv.y,flipY));vec4 c=texture(image,p);
if(texel.x>0.){c*=.25;c+=texture(image,p+vec2(texel.x,0.))*.125;c+=texture(image,p-vec2(texel.x,0.))*.125;c+=texture(image,p+vec2(0.,texel.y))*.125;c+=texture(image,p-vec2(0.,texel.y))*.125;c+=texture(image,p+texel)*.0625;c+=texture(image,p-texel)*.0625;c+=texture(image,p+vec2(texel.x,-texel.y))*.0625;c+=texture(image,p+vec2(-texel.x,texel.y))*.0625;}color=c;}
