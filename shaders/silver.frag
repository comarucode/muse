#include <flutter/runtime_effect.glsl>
uniform vec2 sizePx;
uniform float time;
uniform float light;
uniform float phase;
out vec4 fragColor;

// Height squared and analytic slope of a drop.
vec3 drop(vec2 q,float r){
 return vec3(r*r-dot(q,q),-q);
}
vec3 fuse(vec3 a,vec3 b,float k){
 float h=clamp(.5+.5*(a.x-b.x)/k,0.,1.);
 return mix(b,a,h)+vec3(k*h*(1.-h),0.,0.);
}
float strip(float x,float w){
 float q=x/w;
 return 1./(1.+q*q);
}
void main(){
 float t=time+.035*phase;
 vec2 p=(FlutterFragCoord().xy-.5*sizePx)/min(sizePx.x,sizePx.y)*2.1;
 if(sizePx.x>sizePx.y)p=p.yx;
 p.x+=.085*sin(t*3.);
 p.y+=.14*cos(t*4.);
 float a=3.2*p.y+t*6.+1.2*sin(2.4*p.x-t*4.);
 float b=3.6*p.x-t*5.+.8*cos(3.8*p.y+t*3.);
 vec2 q=p+vec2(.19*sin(a),.21*sin(b));
 vec3 h=drop(q-vec2(.23*cos(5.*t),.28*sin(7.*t)),.44);
 h=fuse(h,drop(q-vec2(.30*sin(t*6.),-.62+.32*cos(t*4.)),.34),.24);
 h=fuse(h,drop(q-vec2(.25*sin(t*4.+2.),.64+.29*sin(t*6.)),.37),.19);
 h=fuse(h,drop(q-vec2(.52*cos(t*5.),.91*sin(t*5.)),.21),.09);
 h=fuse(h,drop(q-vec2(-.46*cos(t*7.),1.16*cos(t*4.)),.12),.05);
 h=fuse(h,drop(q-vec2(.58*sin(t*5.),-1.28+.25*sin(t*8.)),.062),.034);
 h=fuse(h,drop(q-vec2(-.61*sin(t*4.),1.35*cos(t*3.)),.037),.012);
 if(h.x<0.){fragColor=vec4(0.,0.,0.,1.);return;}
 vec2 slope=h.yz+.19*cos(a)*h.y*vec2(2.88*cos(2.4*p.x-t*4.),3.2)+.21*cos(b)*h.z*vec2(3.6,-3.04*sin(3.8*p.y+t*3.));
 float c=7.*p.y+4.*p.x+2.7*sin(3.*p.x+2.*p.y+t*4.)-t*6.;
 slope+=.22*sqrt(h.x)*cos(c)*vec2(.64+1.16*cos(3.*p.x+2.*p.y+t*4.),1.);
 vec3 n=normalize(vec3(-slope,sqrt(h.x)+.0001));
 vec3 r=reflect(vec3(0.,0.,-1.),n);
 float u=r.y+.46*r.x+.32*r.z+.12*sin(5.*t);
 float v=r.x-.25*r.z;
 vec3 ice=mix(vec3(.69,.82,1.),vec3(.98,.86,.78),.34*(1.-cos(phase)));
 vec3 col=vec3(.011,.015,.022)+ice*(.40*strip(u+.52,.20)+.88*strip(u+.61,.048)+.31*strip(u+.7,.012))*(.6+.4*r.z);
 col+=vec3(.97,.94,.9)*(.9*strip(v-.55,.062)+.24*strip(v-.42,.14))*smoothstep(-.65,.6,r.y);
 col+=ice*(.62*strip(u-.62,.029)+.105*strip(u-.55,.12))*(.6-.4*r.x);
 col+=vec3(.78,.74,1.)*.45*strip(v+.68,.024)*smoothstep(.2,.8,r.z);
 col+=ice*.45*pow(1.-n.z,4.);
 fragColor=vec4(clamp(col*light*1.72,0.,1.)*smoothstep(0.,.002,h.x),1.);
}
