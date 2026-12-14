// DirectX 11 çizim testi: mavi zemine turuncu üçgen çizer, pikselleri geri okur, 8 sn boyunca gösterir.
// Seçenekler: -alt (alt pencereye çizer) -gec (pencere sonradan gösterilir) -menu (menü çubuklu pencere) -boyut (pencere büyütülür)
typedef unsigned u32; typedef void *P; typedef __SIZE_TYPE__ SZ;
#define W __stdcall
#define IMP extern "C" __declspec(dllimport)
IMP P W LoadLibraryA(const char*); IMP P W GetProcAddress(P,const char*); IMP P W GetStdHandle(u32); IMP const char* W GetCommandLineA(void);
IMP int W WriteFile(P,const void*,u32,u32*,P); IMP void W ExitProcess(u32); IMP u32 W GetTickCount(void);
extern "C" int _fltused=1;
extern "C" void *memset(void*d,int c,SZ n){volatile char*p=(char*)d;while(n--)*p++=c;return d;}
extern "C" void *memcpy(void*d,const void*s,SZ n){volatile char*p=(char*)d;const char*q=(const char*)s;while(n--)*p++=*q++;return d;}
static void out(const char*s){u32 n=0,w;while(s[n])n++;WriteFile(GetStdHandle(-11),s,n,&w,0);}
static void hex(const char*l,u32 v){char b[12];out(l);for(int i=0;i<8;i++){int d=(v>>(28-4*i))&15;b[i]=d<10?'0'+d:'a'+d-10;}b[8]='\n';b[9]=0;out(b);}
static bool has(const char*o){for(const char*c=GetCommandLineA();*c;c++){int i=0;while(o[i]&&c[i]==o[i])i++;if(!o[i])return true;}return false;}
#define VT(o,i) ((*(P**)(o))[i])
template<class...A> static u32 C(P o,int i,A...a){return ((u32(W*)(P,A...))VT(o,i))(o,a...);}
template<class R,class...A> static R F(P f,A...a){return ((R(W*)(A...))f)(a...);}
struct SCD{u32 w,h,rn,rd,fmt,scan,scal,sc,sq,usage,cnt;P hwnd;int windowed;u32 eff,flags;};
struct TD{u32 w,h,mips,arr,fmt,sc,sq,usage,bind,cpu,misc;}; struct MAP{char*data;u32 row,depth;};
static const unsigned char iidTex[16]={0xf2,0xaa,0x15,0x6f,0x08,0xd2,0x89,0x4e,0x9a,0xb4,0x48,0x95,0x35,0xd3,0x4f,0x9c};
static const char src[]="float4 vs(uint i:SV_VertexID):SV_Position{float2 p=float2(i==1?0.0:(i==0?-0.8:0.8),i==1?0.8:-0.8);return float4(p,0,1);} float4 ps():SV_Target{return float4(1,0.5,0,1);}";
static SCD d; static TD td; static char msg[64]; static float col[4]={0,0,0.5f,1},vp[6]={0,0,640,480,0,1}; static u32 lv[2]={0xb100,0xb000}; static MAP m;
#define Z ((P)0)
extern "C" void entry(void){
 P u=LoadLibraryA("user32.dll"),dx=LoadLibraryA("d3d11.dll"),cc=LoadLibraryA("d3dcompiler_47.dll"); if(!dx){out("d3d11 YUKLENMEDI\n");ExitProcess(2);} out(sizeof(P)==4?"32 bit, d3d11 yuklendi\n":"64 bit, d3d11 yuklendi\n");
 bool child=has("-alt"),late=has("-gec"),menu=has("-menu"),size=has("-boyut"); P cw=GetProcAddress(u,"CreateWindowExA"),show=GetProcAddress(u,"ShowWindow"),hm=Z;
 if(menu){hm=F<P>(GetProcAddress(u,"CreateMenu"));F<int>(GetProcAddress(u,"AppendMenuA"),hm,0u,(SZ)1,"Dosya");}
 P w=F<P>(cw,0u,"STATIC","DXMT deneme",late?0x00CF0000u:0x10CF0000u,200,150,656,519+(menu?20:0),Z,hm,Z,Z),t=w;
 if(child)t=F<P>(cw,0u,"STATIC","",0x50000000u,160,120,320,240,w,Z,Z,Z);
 d.w=640;d.h=480;d.rn=60;d.rd=1;d.fmt=28;d.sc=1;d.usage=0x20;d.cnt=2;d.hwnd=t;d.windowed=1;d.eff=4;
 P sc=0,dev=0,ctx=0;u32 fl=0;
 u32 hr=F<u32>(GetProcAddress(dx,"D3D11CreateDeviceAndSwapChain"),Z,1u,Z,0u,(u32*)lv,2u,7u,&d,&sc,&dev,&fl,&ctx);
 hex("aygit+zincir hr=",hr); hex("ozellik duzeyi=",fl); if(hr>>31)ExitProcess(3);
 P bb=0,rtv=0,st=0,vb=0,pb=0,er=0,vs=0,ps=0; u32 bad=0;
 bad|=C(sc,9,0u,iidTex,&bb); bad|=C(dev,9,bb,Z,&rtv);
 P comp=GetProcAddress(cc,"D3DCompile");
 bad|=F<u32>(comp,src,(SZ)(sizeof src-1),Z,Z,Z,"vs","vs_5_0",0u,0u,&vb,&er); bad|=F<u32>(comp,src,(SZ)(sizeof src-1),Z,Z,Z,"ps","ps_5_0",0u,0u,&pb,&er);
 #define BP(b) F<P>(VT(b,3),b)
 #define BS(b) F<SZ>(VT(b,4),b)
 bad|=C(dev,12,BP(vb),BS(vb),Z,&vs); bad|=C(dev,15,BP(pb),BS(pb),Z,&ps);
 td.w=640;td.h=480;td.mips=td.arr=1;td.fmt=28;td.sc=1;td.usage=3;td.cpu=0x20000; bad|=C(dev,5,&td,Z,&st); hex("kurulum hatalari=",bad); if(bad>>31)ExitProcess(4);
 u32 t0=GetTickCount(),n=0,pr=0; P peek=GetProcAddress(u,"PeekMessageA"),disp=GetProcAddress(u,"DispatchMessageA");
 do{ while(F<int>(peek,(P)msg,Z,0u,0u,1u))F<SZ>(disp,(P)msg);
  C(ctx,50,rtv,(float*)col); C(ctx,33,1u,&rtv,Z); C(ctx,44,1u,(float*)vp); C(ctx,24,4u); C(ctx,11,vs,Z,0u); C(ctx,9,ps,Z,0u); C(ctx,13,3u,0u);
  if(n==0){C(ctx,47,st,bb);hex("Map hr=",C(ctx,14,st,0u,1u,0u,&m)); if(m.data){hex("kose (ff800000 bekl.)=",*(u32*)(m.data+m.row*5+20));hex("orta (ff007fff bekl.)=",*(u32*)(m.data+m.row*260+1280));} C(ctx,15,st,0u);}
  pr|=C(sc,8,1u,0u); n++; u32 e=GetTickCount()-t0;
  if(late&&e>1500){F<int>(show,w,5);late=false;} if(size&&e>2500){F<int>(GetProcAddress(u,"SetWindowPos"),w,Z,150,100,900,700,4u);size=false;}
 }while(GetTickCount()-t0<8000);
 hex("Present hr=",pr); hex("8 sn kare (hex)=",n); ExitProcess(0);}
