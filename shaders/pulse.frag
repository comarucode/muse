#include <flutter/runtime_effect.glsl>
uniform vec2 sizePx;
uniform float time;
uniform float light;
uniform float phase;
uniform vec3 music;
uniform float flow;
out vec4 fragColor;
void main(){
 vec2 p=(FlutterFragCoord().xy-.5*sizePx)*2.34/min(sizePx.x,sizePx.y);
 if(sizePx.x>sizePx.y)p=p.yx;
 float bass=music.x,energy=music.y,hit=music.z;
 float t=time*3.+phase*.22+flow;
 p+=vec2(.068*sin(t),.13*cos(t));
 p.y*=.78;
 float r=length(p);
 if(r>1.3||r<.04){fragColor=vec4(0.,0.,0.,1.);return;}
 float a=atan(p.y,p.x)+t;
 float u=a+.55*sin(2.*a-t*3.+r*3.)+.25*cos(a+t*2.);
 float d=r*(1.+.14*sin(3.*a+2.*r-t*2.)+.105*cos(5.*a-3.*r+t*2.));
 float v=(d-.52-.115*bass-.063*hit+.065*sin(2.*u+t*2.))/(.26+.084*energy);
 float f=v+.24*sin(u*3.-v*2.+t)+.075*sin(5.*a+v*3.-t*3.);
 float mask=smoothstep(.0,.32,1.-abs(v))*smoothstep(.06,.2,r);
 float rail=f*15.+t*1.9098593;
 float line=abs(fract(rail)-.5);
 float lines=.034/(.042+line*line*8.);
 float glint=pow(.5+.5*cos(u*2.+v*3.+t),5.);
 float ripple=pow(.5+.5*sin(v*4.-flow*9.+u),6.)*hit;
 vec3 tint=mix(vec3(.26,.46,.88),vec3(.43,.94,.85),.5+.5*sin(u+v+t));
 tint=mix(tint,vec3(1.,.88,.71),glint*.76);
 vec3 col=tint*mask*(lines+.047)*(.42+glint*1.35+.53*energy+ripple*1.3);
 col+=mask*tint*.15*exp(-abs(f)*9.);
 fragColor=vec4(clamp(col*light*1.45,0.,1.),1.);
}
