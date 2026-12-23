#include <algorithm>
#include <cmath>
#include <fstream>
#include <vector>
#include <random>
#include <cassert>
#include <cstdio>
#include <cstdlib>
#include <string>
using namespace std;
using F=float;
const F tau=6.2831853;
F sat(F v){return clamp(v,0.f,1.f);}
F S(F a,F b,F t){F v=sat((t-a)/(b-a));return v*v*(3-2*v);}
F sq(F x){return x*x;}
struct V{
 F x,y,z;
 V operator+(V b)const{return{x+b.x,y+b.y,z+b.z};}
 V operator*(F k)const{return{x*k,y*k,z*k};}
 V rot(F a)const{return{x*cosf(a)-y*sinf(a),x*sinf(a)+y*cosf(a),z};}
 V tilt(F a)const{return{x,y*cosf(a)-z*sinf(a),z*cosf(a)+y*sinf(a)};}
};
V gold{255,144,42},ice{48,167,255},white{255,232,183};
int W,H;F sc,X,Y,eye,roll,tilt,light; vector<unsigned char> pix;
void put(int x,int y,V c){
 auto p=pix.data()+3*(y*W+x);
 p[0]=min(255,int(p[0]+c.x));p[1]=min(255,int(p[1]+c.y));p[2]=min(255,int(p[2]+c.z));
}
void dot(F x,F y,F r,V c){
 r=max(.85f,r*sc);F q=1/(r*r);
 for(int j=max(0,int(y-r));j<=min(H-1,int(y+r));j++){
 F v=1-sq(j-y)*q;
 for(int i=max(0,int(x-r));i<=min(W-1,int(x+r));i++){
 F m=v-sq(i-x)*q;if(m>0)put(i,j,c*m);
 }}
}
V project(V v){
 v=v.tilt(tilt).rot(roll);
 F k=920*sc/max(.03f,eye-v.z);
 return {X+v.x*k,Y+v.y*k,k/sc};
}
void line(V a,V b,F r,V c){
 if(a.z>4500||b.z>4500)return;
 F n=max(abs(a.x-b.x),abs(a.y-b.y));if(n>W*2)return;
 int k=max(1,int(n/max(1.f,sc)));
 for(int i=0;i<k;i++){F u=F(i)/k;dot(a.x+(b.x-a.x)*u,a.y+(b.y-a.y)*u,r,c);}
}
struct Seed{F a,b,h,k,j,l;};
Seed seeds[41000]; V env[1800];
vector<pair<int,V>> layer(string file){
 ifstream f(file,ios::binary);string a;int w,h,m;f>>a>>w>>h>>m;f.get();assert(w==W&&h==H);
 vector<pair<int,V>> out;
 f.read((char*)pix.data(),pix.size());
 for(int i=0;i<W*H;i++)if(pix[3*i])out.push_back({i,{F(pix[3*i]),F(pix[3*i+1]),F(pix[3*i+2])}});
 return out;
}
int main(int argc,char**argv){
 W=atoi(argv[1]);H=atoi(argv[2]);sc=min(W,H)/1080.f;
 pix.resize(W*H*3);auto title=layer("name.ppm");
 ifstream("env",ios::binary).read((char*)env,sizeof env);
 mt19937 gen(718);auto rnd=[&](){return gen()/4294967296.f;};
 for(auto &s:seeds)s={tau*rnd(),2*rnd()-1,rnd(),rnd(),rnd(),rnd()};
 for(int frame=atoi(argv[3]);frame<1778;frame+=atoi(argv[4])){
 F t=frame/120.f, d=t-5.78f, hit=max(0.f,d), flash=d<0?0:expf(-hit*5),fly=S(.32,3.3,t),close=S(4.34,5.74,t),back=S(8.1,11.08,t),finish=S(12.25,14.8,t),start=S(.32,.82,t);
 auto [bass,mid,hi]=env[frame];
 // Ease out the camera and damp the final frequency response.
 F settled=S(11.1,13.6,t);
 mid=mid*(1-settled)+.21*settled;
 bass=bass*(1-settled)+.20*settled;
 hi=hi*(1-settled)+.12*settled;
 F zoom=1-.45*finish, gy=(1-close)+back*(1-.48*finish);
 eye=14-9.6*fly-1.38*S(3.1,5.7,t)+2.1*S(5.78,6.45,t)-1.2*S(6.5,9,t)+.68*back-.28*mid;
 tilt=.04*sin(t*2)*(1-fly)+.38*sin((t-3)*1.55)*fly*(1-back);
 roll=-.74+1.1*fly+.25*sin(t*1.24)+1.64*S(5.1,9.7,t);
 X=W*.5+sc*(150*sin(t*1.9)*(1-fly)+140*sin((t-3.3)*1.4)*fly*(1-close)+135*sin(hit*1.2)*S(0,1,hit)*(1-back));
 Y=H*.5+sc*(92*cos(t*1.45)*(1-fly)-88*back*(1-finish)+64*sin(hit*1.8)*S(0,1,hit)*(1-back));
 F pulse=start*(.32+.48*bass+.35*mid)*(1-.93*close*(1-S(0,.02,hit)))*(1-.66*finish);
 // Dust scattering and radial shafts sampled on a lower resolution grid.
 int step=max(1,int(sc*3));int cols=W/step+2;
 vector<V> prev(cols),row(cols);
 for(int y0=0;y0<H+step;y0+=step){
 for(int i=0;i<cols;i++){
 F x=(i*step-X)/sc,y=(y0-Y)/sc,r=sqrtf(x*x+y*y),a=atan2f(y,x)+.24*t;
 F haze=(.55+.24*sin(7*a+.004*r)+.18*sin(19*a+t)+.08*sin(53*a-.52*t)+.07*sin(134*a))*(1-finish);
 F glob=1/(1+sq(r/(103+110*mid+290*flash)));
 F ray=1/(1+sq(y/(2+flash*14))+sq(x/510));
 F core=1/(1+sq(r/(18+22*bass+94*flash)));
 F wave=d>0?expf(-abs(r-1120*hit)/36)*expf(-hit*1.4):0;
 // Polar fragment shader: rotating caustics on the ion shell, scattering
 // along the flare axis and chromatic separation at the shock front.
 F radial=r*eye/(920*zoom);
 F field=.79+.034*sinf(7*a+t*1.9)+.023*sinf(13*a-t*2.4);
 F shell=1/(1+sq((radial-field)*20));
 F caustic=.42+.58*sq(cosf(5*a+radial*8-t));
 F filaments=powf(.5+.5*sinf(18*a+3*sinf(5*a+t)+5*radial-t*2),6);
 F lightBand=pulse*(1-.85*finish)*gy;
 F spectral=lightBand*shell*(.23+.52*caustic+.24*filaments);
 F shock=hit>0?expf(-fabsf(r-1120*hit-13)/9-1.9*hit):0;
 V shader=ice*(.62*spectral+.31*lightBand*filaments*glob+.43*shock)
         +gold*(.36*spectral*caustic+(.32+.38*hi)*ray*lightBand)
         +white*(.48*wave*flash+.15*spectral*filaments);
 V c=shader+ice*((.25+haze)*glob*pulse*(.58-.48*back)+.52*wave)+gold*(glob*pulse*(.10+.39*back+.14*haze)+core*pulse*1.4)+white*((.21+flash)*ray*pulse+core*(.58*pulse+2*flash))+V{18,19,24}*finish;
 row[i]=c;
 }
 if(y0)for(int y=y0-step;y<min(y0,H);y++){
 F f=F(y-y0+step)/step;unsigned char*p=pix.data()+y*W*3;
 V c=prev[0]*(1-f)+row[0]*f;
 for(int x=0,i=1;x<W;i++){
 V end=prev[i]*(1-f)+row[i]*f,inc=(end+c*(-1))*(1.f/step);
 for(int j=0;j<step&&x<W;j++,x++){*p++=min(255.f,c.x);*p++=min(255.f,c.y);*p++=min(255.f,c.z);c=c+inc;}c=end;
 }}
 swap(prev,row);
 }
 // Fly through the entrance gates, then orbit a counter-rotating gimbal.
 auto ring=[&](F radius,F depth,F pitch,F bank,F spin,V col,F power,int mode){
 if(power<.01||depth>eye+.5)return;
 auto at=[&](F a,F r){return project(V{r*cosf(a),r*sinf(a),0}.tilt(pitch).rot(bank)+V{0,0,depth});};
 int n=720;
 for(int i=0;i<n;i++){
 F a=tau*i/n+spin;
 if(mode==1&&i%120>84)continue;
 F br=(.49+.38*sq(sin(3*a+t))+1.1*powf(abs(cosf(3*a-t)),38))*power;
 V p=at(a,radius),b=at(a+tau/n,radius);
 line(p,b,mode==1?1.68:.67,col*(br*(mode==1?.36:.57)));
 if(mode==2&&i%3==0)line(p,at(a,radius*(i%30?.982:.926)),.74,col*br);
 if(mode==1&&i%120==0){dot(p.x,p.y,12,col*(.18*power));dot(p.x,p.y,2.65,white*power);}
 }};
 for(int j=0;j<6;j++){
 F z=12-j*1.41,p=start*(1-fly)*S(.16,1.1,eye-z);
 ring(1.42,z,0,0,t*.29+j,ice,p*.83,2);
 ring(1.49,z,0,0,-t*.43+j,gold,p,1);
 }
 for(int j=0;j<3;j++){
 F u=t*(j==1?-.66:.41)+j*2.09, r=(1.04+j*.142)*(.95+.04*bass)*(.28+.72*gy),pitch=(.36+.96*sin(.83*t+j))* (1-.87*back);
 V c=j==1?ice:gold;F power=start*gy*S(.6,2.8,t);
 ring(r,0,pitch,u,u*2,c,power,1);ring(r+.034,0,pitch,u,u*2,c,power*.64,0);
 if(j==2)ring(r+.113,0,pitch,u,-u,c,power*.94,2);
 }
 for(int i=0;i<41000;i++){
 auto [a,b,h,k,j,l]=seeds[i];F lum=start*(.18+.82*sq(l))*(.75+.25*sin(t*3+a*20));
 if(i<8500){
 V p=project({b*12,(k-.5f)*15,17*h-4});
 if(p.z>1200)continue;
 V c=(j>.75?gold:ice)*(lum*(1-finish)*min(1.f,p.z/120));
 dot(p.x,p.y,min(2.4f,.53f+p.z*.003f),c);
 if(eye>4.6&&p.z>160)line(p,p+(V{X,Y,0}+p*(-1))*(.00015*p.z),.58,c*.48);
 continue;
 }
 F z=b,ang=a+.33*t+.62*b+.15*sin(6*b+t);
 F sphere=sqrtf(1-z*z);
 F r=.79+.048*sin(7*a+11*b+t*3)+.09*hi*sin(9*b-t*4);
 if(i<16800)r*=.22+.79*h;
 if(i>28000)r+=3.5*sq(k)*(1-back);
 F inward=S(4.33+.63*h,5.77,t);
 r*=1-.96*inward;
 F travel=1-expf(-hit*(1.3+2.6*k));
 F recover=S(8+1.16*h,11.04+.31*k,t);
 if(d>0){
 F dist=(i>33000?4.8+.1*sin(a*21):.43+4.9*sq(k))*travel;
 r=dist*(1-recover)+recover*(.81+.038*sin(6*a+10*b+2*t)+.065*hi*sin(11*b+t*7))*(i<16800?.24+.76*h:1);
 ang+=hit*(.15+.44*k)+recover*2.5;
 if(i>33000){z=b*(.035+.965*recover);sphere=sqrtf(1-z*z);}
 }
 r*=zoom;
 V v=V{sphere*cosf(ang),sphere*sinf(ang),z}.tilt(.71+.44*sin(.7*t));
 // Differential rotation along the shell keeps the return continuous.
 v=v.rot(.18*sinf(b*6+t*1.1)*recover);
 V p=project(v*r);
 if(p.z>1800||p.x<0||p.y<0||p.x>=W||p.y>=H)continue;
 F q=(.26+.74*S(.35,3,t))*(i>28000?.44:1)*(.55+.45*min(1.f,p.z/210))*lum*(.56+.61*hi)*(1-.66*finish)*(1-.88*inward*(1-S(0,.06,hit)));
 V c=(j<.19?white:(j<.47?ice:gold))*q;
 F sz=(.58+1.23*sq(h))*min(2.5f,.54f+p.z/350);
 if(l>.92){dot(p.x,p.y,sz*5,c*.085);dot(p.x,p.y,sz*1.32,c);}
 dot(p.x,p.y,sz,c);
 F tail=(.12*flash+.012*expf(-hit*1.1)*(d>0)+.028*inward*(1-close))*h;
 if(tail>.001&&l>.57)line(p,p+(V{X,Y,0}+p*(-1))*tail,.68,c*.53);
 }
 if(d>0&&d<1.7)for(int i=0;i<3;i++)ring((5.7-i*.52)*hit,0,.25+i*.36,-roll+.19,0,i==1?gold:ice,1.9*expf(-hit*1.9),0);
 {
 F alpha=S(10.88,11.54,t)*(1-S(12.52,13.64,t));
 if(alpha>0)for(auto [i,c]:title){
 auto p=pix.data()+i*3;F f=1-alpha;
 p[0]=p[0]*f+c.x*alpha;p[1]=p[1]*f+c.y*alpha;p[2]=p[2]*f+c.z*alpha;
 }}
 fwrite(pix.data(),1,pix.size(),stdout);
 }}
