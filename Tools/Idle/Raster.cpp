// A deterministic CPU cel renderer for orthographic sprite sequences.
// Blender evaluates the pose, morph targets, vertex weights and custom normals.
// Input and output use sRGB. All coverage samples are resolved in premultiplied
// space, then written with unassociated alpha. No GPU or foreground canvas.
#include <png.h>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <algorithm>
#include <vector>
#include <cstdio>
#include <cstdlib>
using std::min;
using std::max;
using std::vector;
struct V {
    float x,y,z;
    V operator+(V a) const {return {x+a.x,y+a.y,z+a.z};}
    V operator-(V a) const {return {x-a.x,y-a.y,z-a.z};}
    V operator*(V a) const {return {x*a.x,y*a.y,z*a.z};}
    V operator*(float a) const {return {x*a,y*a,z*a};}
    float dot(V a) const {return x*a.x+y*a.y+z*a.z;}
    V unit() const {return *this*(1.f/std::sqrt(max(1e-15f,dot(*this))));}
};
struct T { float x,y; };
struct C { uint8_t r,g,b,a; };
static inline float sat(float x) {return max(0.f,min(x,1.f));}
static inline float blend(float x,float l,float h) {float k=sat((x-l)/(h-l));return k*k*(3-2*k);}
static V mix(V a,V b,float x){return a+(b-a)*x;}
static uint8_t byte(float x){return uint8_t(min(255.f,max(0.f,x+.5f)));}
static V col(C c){return {float(c.r),float(c.g),float(c.b)};}
static C pack(V a,float alpha=255){return {byte(a.x),byte(a.y),byte(a.z),byte(alpha)};}
struct Surface {
    int w=1,h=1;
    vector<C> image;
    int kind=0; bool cut=false;
    V tint={1,1,1};
    C tex(float u,float v) const {
        if(w==1)return image[0];
        u=(u-std::floor(u))*w-.5f;
        v=(1.f-v+std::floor(v))*h-.5f;
        int i=int(std::floor(u)),j=int(std::floor(v));
        float x=u-i,y=v-j;
        i=max(0,min(i,w-1));j=max(0,min(j,h-1));
        int r=min(w-1,i+1),s=min(h-1,j+1);
        C a=image[i+j*w],b=image[r+j*w],c=image[i+s*w],d=image[r+s*w];
        float alpha=cut?((a.a+(b.a-a.a)*x)*(1-y)+(c.a+(d.a-c.a)*x)*y):255.f;
        return pack(mix(mix(col(a),col(b),x),mix(col(c),col(d),x),y),alpha);
    }
};
static vector<Surface> palette;
static int W,H,N,w,h;
static float scale,mid,floorY,cs,sn;
static vector<float> depth;
static vector<C> frame,diffuse;
static vector<uint8_t> style;
static V light,eye,halfway;
static constexpr float air=1000.f;
static constexpr V white={1,1,1};
enum {body=0,face=1,eyes=2,hair=3,wing=4,metal=5,glow=6,cloth=7,flat=8,unagi=9,flag=10,ember=11,silk=12,enamel=13,mantle=14,crimson=15,crystal=16,starlight=17};
extern "C" void reset() {palette.clear();}
extern "C" int pigment(const char *file,int type,int cut,float r,float g,float b) {
    Surface s;
    s.kind=type;s.cut=cut!=0;
    if(file && file[0]) {
        png_image raw{};raw.version=PNG_IMAGE_VERSION;
        if(!png_image_begin_read_from_file(&raw,file))return -1;
        if(raw.width>8192||raw.height>8192||!raw.width||!raw.height){png_image_free(&raw);return -1;}
        s.w=raw.width;s.h=raw.height;
        raw.format=PNG_FORMAT_RGBA;
        s.image.resize(s.w*s.h);
        if(!png_image_finish_read(&raw,nullptr,s.image.data(),0,nullptr))return -1;
        s.tint={r,g,b};
    } else s.image.push_back(pack({r,g,b}));
    palette.emplace_back(std::move(s));return int(palette.size()-1);
}
// A procedural, immutable colour map (constellation on the wind flag).
extern "C" int fabric(const C *image,int width,int height) {
    if(!image||width<1||height<1||width>4096||height>4096)return -1;
    Surface s;s.kind=flag;s.w=width;s.h=height;s.cut=true;
    s.image.assign(image,image+width*height);
    palette.emplace_back(std::move(s));
    return int(palette.size()-1);
}
// Costume work uses the original UVs and folds on shared pieces. An indexed
// material range replaces the base colour, retaining high-frequency detail.
extern "C" int dye(int index, int kind, const C *lookup) {
    if(index<0 || index>=int(palette.size()) || !lookup)return -1;
    Surface s=palette[index]; s.kind=kind; s.tint={1,1,1};
    for(C& c:s.image) {
        C v=lookup[int(c.r>>2)*4096+int(c.g>>2)*64+int(c.b>>2)];
        c.r=v.r;c.g=v.g;c.b=v.b;
    }
    palette.emplace_back(std::move(s));return int(palette.size()-1);
}
extern "C" int textile(const C *image,int width,int height,int kind) {
    int id=fabric(image,width,height);
    if(id>=0)palette[id].kind=kind;
    return id;
}
static float reveal=1,altitude=1,direction=1;
extern "C" void materialize(float u,float height,float dir) {
    reveal=sat(u);altitude=1.f/max(.1f,height);direction=dir;
}
static inline float field(float x,float y) {
    // Smooth, spatially fixed noise. Particles stay coherent between exposures.
    int i=int(floorf(x)),j=int(floorf(y));
    auto seed=[](int a,int b) {
        uint32_t q=uint32_t(a)*8177u+uint32_t(b)*71951u+11003;
        q=(q^(q>>12))*17317931u;
        q=(q^(q>>9))*619907u;
        return (q&65535u)/65535.f;
    };
    float u=x-i,v=y-j;
    u=u*u*(3-2*u);v=v*v*(3-2*v);
    float l=seed(i,j),r=seed(i+1,j),b=seed(i,j+1),d=seed(i+1,j+1);
    return (l+(r-l)*u)*(1-v)+(b+(d-b)*u)*v;
}
extern "C" void begin(int width,int height,int factor,float units,float center,float floor,float tilt) {
    reveal=1;W=width;H=height;N=factor;w=W*N;h=H*N;
    scale=units*N;mid=w*.5f-center*scale;floorY=floor*N;
    cs=cosf(tilt);sn=sinf(tilt);
    light=V{-.43f,-.59f,.68f}.unit();
    eye={0,-cs,sn};halfway=(light+eye).unit();
    depth.assign(w*h,air);diffuse.resize(w*h);style.resize(w*h);
    frame.assign(W*H,{0,0,0,0});
}
static V project(V p){return {mid+p.x*scale,floorY-(p.z*cs+p.y*sn)*scale,p.y*cs-p.z*sn};}
static V lit(V v,V n,V color,int k,float u,float t) {
    n=n.unit();
    if(n.dot(eye)<0)n=n*-1;
    float l=n.dot(light),f=n.dot(eye),shine=n.dot(halfway);
    V out;
    if(k==flat||k==glow) return color;
    if(k==ember) {
        // Preserve the supplied iris, pupil, sclera and horn silhouette.
        // The cyan rim follows the turning surface instead of a screen dot.
        float red=blend(color.x-max(color.y,color.z),20,79);
        float pearl=blend((color.x+color.y+color.z)/3.f,91,165);
        V surface=mix({29,44,113},{65,98,183},blend(color.z,28,90));
        surface=mix(surface,{254,250,255},pearl);
        surface=mix(surface,{255,68,164},red);
        float rim=1.f-blend(f,.035f,.66f);
        return mix(surface,{81,223,255},rim*rim*.87f)+V{21,21,47}*(1.f-f);
    }
    if(k==silk) {
        // Vermilion transitions to champagne on the underside of the ribbon.
        float body=blend(color.x-color.z,4,122);
        V warm=mix({253,220,187},{172,40,36},body);
        float roll=blend(shine,.75f,.989f)*.41f;
        return mix(warm*(.87f+.16f*blend(l,-.15f,.55f)),{255,224,175},roll);
    }
    if(k==enamel) {
        float hot=blend(color.x,152,207);
        V dark=color*V{.65f,.86f,.97f};
        float gloss=blend(shine,.904f,.983f);
        return mix(dark,color,hot)*(.71f+.365f*blend(l,-.26f,.42f))
            +V{58,59,71}*gloss+V{11,17,19}*(1.f-f);
    }
    if(k==crimson) {
        // The paired fins at the back of each boot have a separate
        // enamel finish. Limit the glow to their existing UV islands.
        if(v.z<.663f && u>.729f && u<.84f && t>.572f && t<.616f) {
            float flare=blend(u,.721f,.843f);
            float gleam=blend(shine,.804f,.972f);
            float texture=sat(color.y*.009f);
            return mix({184,21,66},{255,74,122},.15f+flare*.67f+texture*.19f)
                 + V{35,55,60}*gleam;
        }
        k=body;
    }
    if(k==starlight) {
        float tips=1.f-blend(v.z,1.066f,1.322f);
        color=mix(color,color*V{.681f,.795f,1.19f}+V{20,29,65},tips*.826f);
        k=hair;
    }
    if(k==crystal) {
        float edge=blend(color.x,91.f,132.f);
        float gold=blend(color.x-color.z,18.f,50.f);
        color=mix(color,V{122,145,179},edge*(1.f-gold)*.39f);
        k=metal;
    }
    if(k==mantle) {
        // Blue inner panels pick up the light of the standard. Preserve
        // the printed relief and the gold fittings above the split.
        float h=1.f-blend(v.z,.27f,1.16f);
        float lining=blend(color.x-color.z,5.f,44.f)*h;
        float lightness=color.dot({.224f,.683f,.093f});
        V weave={.29f*lightness,.448f*lightness,1.06f*lightness};
        color=mix(color,weave,lining);
        float fold=blend(l,-.37f,.42f);
        float edge=1.f-blend(f,.027f,.321f);
        return color*(.692f+.39f*fold)+V{9,25,87}*(h*(.62f+.38f*fold))+V{21,33,59}*edge;
    }
    if(k==flag) {
        // Keep the field dark. Grazing light skims the silk and turns
        // from indigo to ice on the last fold, clear of the white stars.
        V fold=mix({.58f,.69f,.92f},{1.11f,1.1f,1.05f},blend(l,-.2f,.72f));
        float hot=blend(color.x,165,232);
        float rim=1.f-blend(f,.06f,.72f);
        float edge=blend(u,.515f,.93f);
        float silk=blend(shine,.835f,.996f)*(.25f+.75f*edge);
        V c=color*fold+V{12,26,54}*(.53f*rim)+V{27,58,104}*(.66f*rim*edge);
        c=c+V{39,57,122}*(.53f*silk)+V{25,49,63}*(edge*edge);
        return mix(c,color,hot);
    }
    if(k==face||k==eyes){
        // The face ramp is shallow. Retain the painted mouth, blush and eyes.
        out=color*(k==face?V{1.046f,1.038f,1.044f}:V{1.065f,1.055f,1.065f});
        if(k==face) out=out*mix({1.f,.90f,.93f},white,blend(l,-.49f,-.31f));
        return out;
    }
    if(k==unagi && v.z<.87f) {
        float sock=1.f-blend(std::max(color.x,color.y),6,23);
        if(sock>.01f && u>.78f && t<.358f) {
            // A fine diamond knit in mesh UV space. Fade grazing texels
            // so the fine pattern does not strobe as the ankle pivots.
            float a=std::abs(std::sin((u*165.f+t*164.f)*3.14159265f));
            float b=std::abs(std::sin((u*165.f-t*164.f)*3.14159265f));
            float thread=blend(min(a,b),.11f,.36f);
            float weave=(thread-.38f)*blend(f,.26f,.72f);
            V dark=mix({39,38,54},{66,65,80},blend(l,.37f,.78f));
            color=mix(color,dark+V{37,34,36}*weave,sock);
        } else color=mix(color,mix({28,27,39},{46,46,60},blend(l,.37f,.78f)),sock);
    }
    const float soft=blend(l,.10f,.179f);
    V hue=k==hair?V{.78f,.704f,.804f}:V{.786f,.748f,.84f};
    if(k==wing) hue=V{.77f,.79f,.925f};
    if(k==metal) hue=V{.70f,.71f,.81f};
    V tone=mix(hue,white,soft);
    tone=tone*(.98f+sat(l+.075f)*.087f);
    out=color*tone;
    float g=out.dot({.224f,.683f,.093f});
    out=mix({g,g,g},out,1.115f);
    if(k==hair) {
        float sheen=blend(shine,.928f,.96f)*sat((color.x+color.y+color.z-180.f)/170.f)*(1.f-.71f*blend(shine,.966f,.987f));
        out=out+V{26,24,24}*sheen;
    }
    if(k==metal||k==wing) {
        float sheen=blend(shine,.900f,.946f)*.19f+blend(shine,.969f,.992f)*.76f;
        out=out+(k==wing?V{18,24,44}:V{66,64,73})*sheen;
    }
    // A warm edge opposite the cool reflected light. Use normals rather than
    // screen coordinates so the line moves with the silhouette during spins.
    float rim=1.f-blend(f,.04f,k==wing?.35f:.29f);
    V rimColor=mix(V{44,56,90},V{78,54,35},blend(l,-.05f,.46f));
    out=out+rimColor*(rim*(k==wing?1.12f:.59f));
    return out;
}
static void raster(const V *vertices,const V *normals,const T *uv,
                   int ntris,const int *indices,const int *mats,const V *pts,
                   int step=1,int iX=0,int iY=0) {
    for(int j=0;j<ntris;++j) {
        int m=mats[j];
        if(m<0||m>=int(palette.size()))continue;
        const Surface& mat=palette[m];
        int i0=indices[3*j],i1=indices[3*j+1],i2=indices[3*j+2];
        V a=pts[i0],b=pts[i1],c=pts[i2];
        V u=b-a,v=c-a;
        float det=u.x*v.y-v.x*u.y;
        if(std::abs(det)<.0001f) continue;
        int l=max(0,int(std::ceil(min({a.x,b.x,c.x})-.5f)));
        int r=min(w-1,int(std::floor(max({a.x,b.x,c.x})-.5f)));
        int t=max(0,int(std::ceil(min({a.y,b.y,c.y})-.5f)));
        int bot=min(h-1,int(std::floor(max({a.y,b.y,c.y})-.5f)));
        float dx=v.y/det,dy=-v.x/det,ex=-u.y/det,ey=u.x/det;
        if(step>1) {
            l+=(step+iX-l%step)%step;
            t+=(step+iY-t%step)%step;
        }
        for(int y=t;y<=bot;y+=step) {
            float sy=y+.5f-a.y;
            float x0=dy*sy,y0=ey*sy;
            for(int x=l;x<=r;x+=step) {
                float sx=x+.5f-a.x;
                float k=dx*sx+x0,hv=ex*sx+y0,o=1-k-hv;
                if(min(o,min(k,hv))<-.00002f)continue;
                int id=y*w+x;
                float z=a.z+u.z*k+v.z*hv;
                if(mat.kind==eyes) z-=.00015f;
                if(z>=depth[id])continue;
                float tu=uv[i0].x*o+uv[i1].x*k+uv[i2].x*hv;
                float tv=uv[i0].y*o+uv[i1].y*k+uv[i2].y*hv;
                C paint=mat.tex(tu,tv);
                if(mat.cut && paint.a<(mat.kind==flag?3:110))continue;
                V n=normals[i0]*o+normals[i1]*k+normals[i2]*hv;
                V p=vertices[i0]*o+vertices[i1]*k+vertices[i2]*hv;
                V c=lit(p,n,col(paint)*mat.tint,mat.kind,tu,tv);
                int styleId=mat.kind;
                if(std::abs(direction)>1.5f && reveal<.99999f) {
                    // A gold scan advances along the prop in world space.
                    // Keep unlit pixels transparent; the body and clothes
                    // are already in the depth buffer behind the case.
                    float z0=sat(p.z*altitude);
                    float shaft=direction<0?1-z0:z0;
                    float t=reveal*1.36f-.13f-shaft*.83f;
                    float rim=1.f-blend(std::abs(n.unit().dot(eye)),.074f,.40f);
                    float fx=field(p.x*39.f,p.z*41.f);
                    if(t<-.05f && rim<.38f && fx>.031f)continue;
                    float strength=1.f-blend(t-.049f*fx,.003f,.32f);
                    V foil=mix({251,145,93},{255,248,195},.45f*rim+.53f*fx);
                    c=mix(c,foil,strength);
                    if(strength>.3f)styleId=glow;
                } else if (reveal<.99999f) {
                    float pos=sat(p.z*altitude);
                    if(direction<0)pos=1-pos;
                    float tx=p.x+.22f*p.y,ty=p.z+.072f*p.y;
                    float fog=.48f*field(tx*7,ty*7)+.3f*field(tx*19,ty*19)+.22f*field(tx*51,ty*51);
                    float band=reveal*1.62f-.06f-pos*.54f-fog*.46f;
                    if(band<0)continue;
                    V stardust=mix({52,84,208},{147,168,255},blend(fog,.2f,.73f));
                    float rim=1.f-blend(band,0,.069f);
                    stardust=mix(stardust,{215,250,255},rim);
                    c=mix(stardust+c*.25f,c,blend(band,.12f,.53f));
                    if(band<.16f)styleId=glow;
                }
                depth[id]=z;style[id]=styleId;
                diffuse[id]=pack(c,mat.kind==flag ? paint.a : 255);
            }
        }
    }
}
extern "C" void draw(int count,const V *vertices,const V *normals,const T *uv,
                     int ntris,const int *indices,const int *mats) {
    vector<V> pts(count);
    for(int i=0;i<count;++i)pts[i]=project(vertices[i]);
    raster(vertices,normals,uv,ntris,indices,mats,pts.data());
}
// Interleave 9 spatial and temporal samples on fast movements. There are no
// previous-frame image pixels in this pass: all triangles remain depth-tested.
// Keep the shutter short and favor the instant at which the pose is keyed.
extern "C" void moving(int count,const V *vertices,const V *normals,const T *uv,
                       int ntris,const int *indices,const int *mats,const V *previous,
                       float shutter) {
    if(N!=3 || shutter<=0) {
        draw(count,vertices,normals,uv,ntris,indices,mats);
        return;
    }
    vector<V> pts(count),now(count),sweep(count);
    for(int i=0;i<count;++i) {
        now[i]=project(vertices[i]);
        V d=project(previous[i])-now[i];
        float speed=std::sqrt(d.x*d.x+d.y*d.y)/N;
        // Negligible on slower motions. At most 5 pixels of exposure even
        // on the fastest fingertips at 1152 pixels of canvas height.
        sweep[i]=d*(min(shutter,5.f/(speed+.01f))*blend(speed,8,30));
    }
    constexpr int order[9]={4,8,2,1,5,6,7,0,3};
    for(int lane=0;lane<9;lane++) {
        float k=order[lane]*.125f;
        k=k*(.6f+.4f*k);
        for(int i=0;i<count;++i)pts[i]=now[i]+sweep[i]*k;
        raster(vertices,normals,uv,ntris,indices,mats,pts.data(),3,lane%3,lane/3);
    }
}
extern "C" void resolve() {
    int ink=max(1,int(scale*.00155f+.5f));
    int oc=max(1,int(scale*.007f+.5f));
    int rr[4]={-ink,ink,-ink*w,ink*w};
    int ao[8]={-oc,oc,oc*w,-oc*w,(oc*2/3)*(1+w),(oc*2/3)*(1-w),(oc*2/3)*(w-1),-(oc*2/3)*(1+w)};
    for(int y=0;y<H;y++)for(int x=0;x<W;x++) {
        float hits=0;
        V color={0,0,0};
        for(int j=0;j<N;j++)for(int i=0;i<N;i++) {
            int row=y*N+j,idx=row*w+x*N+i;
            float z=depth[idx];
            if(z>=air)continue;
            V c=col(diffuse[idx]);
            int k=style[idx];
            if(row>oc && row<h-oc-1 && k!=glow&&k!=flat&&k!=ember) {
                float edge=0,shadow=0;
                for(int offset:rr)edge=max(edge,depth[idx+offset]-z);
                float e=blend(edge,.012f,.035f);
                if(k==eyes||k==face)e*=.54f;
                if(k==flag)e*=.72f*(1.f-blend(c.z,74.f,164.f));
                for(int offset:ao) {
                    float d=z-depth[idx+offset];
                    shadow+=sat((d-.003f)*38.f)*sat((.094f-d)*16.f);
                }
                if(k==eyes)shadow=0;
                if(k==face)shadow*=.8f;
                c=c*(white-V{.033f,.047f,.038f}*shadow);
                c=mix(c,c*V{.275f,.217f,.32f}+V{15,11,22},e*.91f);
            }
            // A gauzy fly fades to transparency in the desktop matte.
            if(k==flag && diffuse[idx].a!=255) {
                float coverage=diffuse[idx].a/255.f;
                hits+=coverage;color=color+c*coverage;
            } else {++hits;color=color+c;}
        }
        if(hits)frame[y*W+x]=pack(color*(1.f/hits),hits*255.f/(N*N));
    }
}
// Circular glows and four-point glints in world coordinates, correctly occluded.
extern "C" void shine(float x,float y,float z,float size,float power,int rgb,int star,int behind) {
    if(power<=0||size<=0)return;
    V p=project({x,y,z});float X=p.x/N,Y=p.y/N,r=size*scale/N;
    V tint={float((rgb>>16)&255),float((rgb>>8)&255),float(rgb&255)};
    for(int j=max(0,int(Y-r));j<=min(H-1,int(Y+r));j++)for(int i=max(0,int(X-r));i<=min(W-1,int(X+r));i++) {
        float dx=std::abs((i+.5f-X)/r),dy=std::abs((j+.5f-Y)/r),s=dx*dx+dy*dy;
        if(s>=1)continue;
        int id=j*W+i;
        C old=frame[id];
        float a=old.a/255.f;
        float cone=1-s;
        float t=star?max(sat((1.f-std::sqrt(dx)-std::sqrt(dy))*(r*.55f)),cone*cone*cone*.15f):cone*cone*cone*cone;
        float b=sat(power*t);
        if(behind>0||(!behind&&depth[(j*N+N/2)*w+i*N+N/2]<p.z-.015f))b*=1-a;
        float sum=b+a*(1-b);
        if(sum>0)frame[id]=pack((col(old)*(a*(1-b))+tint*b)*(1.f/sum),255.f*sum);
    }
}
extern "C" int save(const char *path) {
    png_image im{};im.version=PNG_IMAGE_VERSION;im.width=W;im.height=H;im.format=PNG_FORMAT_RGBA;
    im.flags|=PNG_IMAGE_FLAG_FAST;
    return png_image_write_to_file(&im,path,0,frame.data(),0,nullptr);
}

// A tapered, depth-aware streak. Used for the luminous lines across the
// blade and short contrails of the airborne particles.
extern "C" void streak(float ax,float ay,float az,float bx,float by,float bz,
                        float width,float power,int rgb,int behind) {
    if (power<=0 || width<=0) return;
    V a=project({ax,ay,az}), b=project({bx,by,bz});
    a.x/=N;a.y/=N;b.x/=N;b.y/=N;
    V d=b-a;
    float rr=width*scale/N, len=d.x*d.x+d.y*d.y;
    if (len<.001f) return;
    V tint={float((rgb>>16)&255),float((rgb>>8)&255),float(rgb&255)};
    int l=max(0,int(min(a.x,b.x)-rr-2)),r=min(W-1,int(max(a.x,b.x)+rr+2));
    int t=max(0,int(min(a.y,b.y)-rr-2)),u=min(H-1,int(max(a.y,b.y)+rr+2));
    for (int j=t;j<=u;j++)for (int i=l;i<=r;i++) {
        float x=(i+.5f)-a.x,y=(j+.5f)-a.y;
        float p=(x*d.x+y*d.y)/len;
        if (p<=0||p>=1) continue;
        float swell=4*p*(1-p),px=x-d.x*p,py=y-d.y*p;
        float rw=.65f+rr*swell;
        float s=(px*px+py*py)/(rw*rw);
        if(s>=1)continue;
        int id=j*W+i;
        C old=frame[id];float alpha=old.a/255.f;
        float k=sat(swell*power*(1-s)*(1-s)*min(1.f,.35f+rr));
        if(behind>0||(!behind&&depth[(j*N+N/2)*w+i*N+N/2]<a.z+d.z*p-.012f))k*=1-alpha;
        float next=k+alpha*(1-k);
        if(next>0)frame[id]=pack((col(old)*(alpha*(1-k))+tint*k)*(1.f/next),255.f*next);
    }
}
