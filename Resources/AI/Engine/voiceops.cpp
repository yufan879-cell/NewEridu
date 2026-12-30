// Qwen3-TTS 12 Hz 0.6B Base, Apple Silicon CPU-only decode.
// FP16 inputs and weights, 32-bit accumulation. No persistent copy of the model.
#include <arm_neon.h>
#include <dispatch/dispatch.h>
#include <algorithm>
#include <cmath>
#include <cstring>
#include <cstdlib>
#include <cstdint>
#define ACCELERATE_NEW_LAPACK
#include <Accelerate/Accelerate.h>
#include <vector>
namespace {
struct Prefill {
    const float16_t* w;
    const float* x;
    float* y;
    int n,rows,b,tile;
};
static void tilePrompt(void* arg,size_t i) {
    const auto& p=*static_cast<const Prefill*>(arg);
    const int offset=int(i)*p.tile;
    const int nr=std::min(p.tile,p.rows-offset);
    static thread_local std::vector<float> buf;
    buf.resize(nr*p.n);
    const float16_t* w=p.w+offset*p.n;
    for(int j=0;j<nr*p.n;j+=8){
        auto a=vld1q_f16(w+j);
        vst1q_f32(buf.data()+j,vcvt_f32_f16(vget_low_f16(a)));
        vst1q_f32(buf.data()+j+4,vcvt_high_f32_f16(a));
    }
    cblas_sgemm(CblasRowMajor,CblasNoTrans,CblasTrans,p.b,nr,p.n,
                1.f,p.x,p.n,buf.data(),p.n,0.f,p.y+offset,p.rows);
}
}
extern "C" int voice_prefill(const float16_t* w,const float* x,float* y,int n,int rows,int b,int tile){
    if(!w||!x||!y||(n!=1024&&n!=2048&&n!=3072)||rows<1||rows>6144||b<1||b>512||tile<1||tile>256)return -1;
    Prefill p{w,x,y,n,rows,b,tile};
    dispatch_apply_f((rows+tile-1)/tile,DISPATCH_APPLY_AUTO,&p,tilePrompt);
    return 0;
}
namespace {
using H = float16_t;
using V = float32x4_t;
constexpr int D = 1024;
static inline float rounded(float x){return float(H(x))*128.f;}
static inline void narrow(const float* x,H* y,int n){
    for (int i=0;i<n;i+=8) {
        auto a=vcvt_f16_f32(vmulq_n_f32(vld1q_f32(x+i),1.f/128));
        auto b=vcvt_f16_f32(vmulq_n_f32(vld1q_f32(x+i+4),1.f/128));
        vst1q_f16(y+i,vcombine_f16(a,b));
    }
}
template<int T> static inline void dot(const H *w,const H *x,int n,float *y,int stride){
    V a[T][8]={};
    for(int j=0;j<n;j+=32) {
        #pragma clang loop unroll(full)
        for(int g=0;g<4;++g) {
            const auto wk=vld1q_f16(w+j+8*g);
            #pragma clang loop unroll(full)
            for(int k=0;k<T;++k) {
                const auto in=vld1q_f16(x+k*n+j+8*g);
                a[k][g*2]=vfmlalq_low_f16(a[k][g*2],wk,in);
                a[k][g*2+1]=vfmlalq_high_f16(a[k][g*2+1],wk,in);
            }
        }
    }
    for(int k=0;k<T;++k){
        auto& s=a[k];
        auto p=(s[0]+s[1])+(s[2]+s[3]);
        auto q=(s[4]+s[5])+(s[6]+s[7]);
        y[k*stride]=rounded(vaddvq_f32(p+q));
    }
}
struct Job {const H* w; const H* x; float* y; int n,rows,count;};
constexpr int tile=64;
template<int T> static void block(void *ctx,size_t index) {
    const auto& j=*static_cast<Job*>(ctx);
    int end=std::min(j.rows,int(index+1)*tile);
    for(int i=int(index)*tile;i<end;++i)
        dot<T>(j.w+i*j.n,j.x,j.n,j.y+i,j.rows);
}
template<int T> static void ecoBlock(void *ctx,size_t index) {
    for(int i=(int)index;i<static_cast<Job*>(ctx)->count;i+=2)block<T>(ctx,i);
}
template<int T> static inline void linear(const H* w, const float* x, float* y, int n,int rows) {
    alignas(64) H tmp[T*3072];
    narrow(x,tmp,T*n);
    static bool eco=std::getenv("ERIDU_ECO")!=nullptr;
    Job j{w,tmp,y,n,rows,(rows+tile-1)/tile};
    if(eco) dispatch_apply_f(2,DISPATCH_APPLY_AUTO,&j,ecoBlock<T>);
    else dispatch_apply_f(j.count,DISPATCH_APPLY_AUTO,&j,block<T>);
}
}
extern "C" int voice_linear(const H* w,const float* x,float* y,int n,int rows,int t) {
    if(!w || !x || !y || (n!=1024 && n!=2048 && n!=3072) || rows<1 || rows>6144 || (t!=1 && t!=2))return -1;
    if(t==1)linear<1>(w,x,y,n,rows);
    else linear<2>(w,x,y,n,rows);
    return 0;
}
namespace {
struct Layer {
    const float *inp,*post,*qn,*kn;
    const H *qkv,*out,*gate,*down;
};
static inline float dotf(const float* a,const float* b,int n){
    V p={},q={},r={},s={};
    for(int i=0;i<n;i+=16) {
        p=vfmaq_f32(p,vld1q_f32(a+i),vld1q_f32(b+i));
        q=vfmaq_f32(q,vld1q_f32(a+i+4),vld1q_f32(b+i+4));
        r=vfmaq_f32(r,vld1q_f32(a+i+8),vld1q_f32(b+i+8));
        s=vfmaq_f32(s,vld1q_f32(a+i+12),vld1q_f32(b+i+12));
    }
    return vaddvq_f32((p+q)+(r+s));
}
static inline void norm(const float* x,const float* w,float* y,int n){
    float scale=1.f/std::sqrt(dotf(x,x,n)/n+1e-6f);
    for(int i=0;i<n;i+=4) vst1q_f32(y+i,vmulq_n_f32(vld1q_f32(x+i),scale)*vld1q_f32(w+i));
}
static inline void rotary(float* x,const float* gain,const float* c,const float* s) {
    norm(x,gain,x,128);
    for(int i=0;i<64;i+=4){
        auto a=vld1q_f32(x+i), b=vld1q_f32(x+i+64), cs=vld1q_f32(c+i), sn=vld1q_f32(s+i);
        vst1q_f32(x+i,a*cs-b*sn);
        vst1q_f32(x+i+64,b*cs+a*sn);
    }
}
constexpr int limit=1024;
static inline void attn(const float* x,const float* k,const float* v,float* y,int n) {
    float tmp[limit],prob[limit];
    float peak=-INFINITY;
    for(int i=0;i<n;++i) {
        tmp[i]=dotf(x,k+i*128,128)*(1.f/std::sqrt(128.f));
        peak=std::max(peak,tmp[i]);
    }
    for(int i=0;i<n;++i)tmp[i]-=peak;
    vvexpf(prob,tmp,&n);
    float sum=0;
    for(int i=0;i<n;++i)sum+=prob[i];
    std::memset(y,0,128*sizeof(float));
    for(int i=0;i<n;++i){
        float a=prob[i]/sum;
        for(int j=0;j<128;j+=4)
            vst1q_f32(y+j,vfmaq_n_f32(vld1q_f32(y+j),vld1q_f32(v+128*i+j),a));
    }
}
struct alignas(64) Scratch {
    float x[2*1024],temp[2*1024],qkv[2*4096],context[2*2048],gate[2*6144],act[2*3072],exp[2*3072];
};
// The residual predictor and the optional compact acoustic stack use
// contiguous groups of 128 elements. Each group has its own scale.
// The speaker encoder and the waveform codec stay at original precision.
constexpr int groupSize=128;
struct Packed { int8_t q[groupSize]; float d; };
static_assert(sizeof(Packed)==132);
static inline void packGroup(const float* x,Packed& row) {
    float32x4_t peak=vdupq_n_f32(0);
    for(int j=0;j<groupSize;j+=4)peak=vmaxq_f32(peak,vabsq_f32(vld1q_f32(x+j)));
    float m=vmaxvq_f32(peak);
    row.d=m/127.f;
    float f=m>1e-22f?127.f/m:0;
    for(int j=0;j<groupSize;j+=16){
        int16x4_t v[4];
        #pragma clang loop unroll(full)
        for(int k=0;k<4;++k)v[k]=vqmovn_s32(vcvtnq_s32_f32(vmulq_n_f32(vld1q_f32(x+j+k*4),f)));
        vst1q_s8(row.q+j,vcombine_s8(vqmovn_s16(vcombine_s16(v[0],v[1])),vqmovn_s16(vcombine_s16(v[2],v[3]))));
    }
}
struct Convert {const H *input; Packed *output;};
static void convertRows(void* arg,size_t tileIdx){
    auto ref=static_cast<Convert*>(arg);
    alignas(64) float x[groupSize];
    for(int i=0;i<64;++i){
        size_t p=tileIdx*64+i;
        auto src=ref->input+p*groupSize;
        for(int j=0;j<groupSize;j+=4)vst1q_f32(x+j,vcvt_f32_f16(vld1_f16(src+j)));
        packGroup(x,ref->output[p]);
    }
}
struct QJob {const Packed* w;const Packed* x;float* y;int groups,rows;};
template<int T> static void multiplyRows(void* arg,size_t tileIdx){
    const auto& job=*static_cast<QJob*>(arg);
    for(int i=int(tileIdx)*64;i<int(tileIdx+1)*64;++i){
        float sum[T]={};
        const auto* w=job.w+i*job.groups;
        for(int g=0;g<job.groups;++g) {
            int32x4_t acc[T][4]={};
            #pragma clang loop unroll(full)
            for(int j=0;j<8;++j) {
                auto a=vld1q_s8(w[g].q+16*j);
                #pragma clang loop unroll(full)
                for(int k=0;k<T;++k)
                    acc[k][j%4]=vdotq_s32(acc[k][j%4],a,vld1q_s8(job.x[k*job.groups+g].q+16*j));
            }
            for(int k=0;k<T;++k){
                auto& z=acc[k];
                float dot=float(vaddvq_s32((z[0]+z[1])+(z[2]+z[3])));
                sum[k]+=dot*(w[g].d*job.x[k*job.groups+g].d);
            }
        }
        for(int k=0;k<T;++k)job.y[k*job.rows+i]=sum[k];
    }
}
template<int T,bool compact> static inline void project(const H* w,const float* x,float* y,int n,int rows) {
    if constexpr(!compact)linear<T>(w,x,y,n,rows);
    else {
        alignas(64) Packed a[T*3072/groupSize];
        for(int i=0;i<T*n/groupSize;++i)packGroup(x+i*groupSize,a[i]);
        QJob j{reinterpret_cast<const Packed*>(w),a,y,n/groupSize,rows};
        dispatch_apply_f(rows/64,DISPATCH_APPLY_AUTO,&j,multiplyRows<T>);
    }
}
template<int T,bool compact=false> void run(const Layer* layers,int count,const float* gain,const float* input,
        float* cache,int width,int start,const float* c,const float* s,float* result) {
    static thread_local Scratch a;
    std::memcpy(a.x,input,T*D*sizeof(float));
    constexpr int hidden=T*D;
    constexpr int gates=T*3072;
    for(int b=0;b<count;++b) {
        const auto& w=layers[b];
        for(int t=0;t<T;++t)norm(a.x+t*D,w.inp,a.temp+t*D,D);
        project<T,compact>(w.qkv,a.temp,a.qkv,D,4096);
        float* k=cache+2*b*width*D;
        float* v=k+width*D;
        for(int t=0;t<T;++t) {
            int pos=start+t;
            float* q=a.qkv+t*4096;
            for(int h=0;h<8;++h){
                int dst=(h*width+pos)*128;
                auto key=q+2048+128*h;
                rotary(key,w.kn,c+t*64,s+t*64);
                std::memcpy(k+dst,key,128*sizeof(float));
                std::memcpy(v+dst,q+3072+128*h,128*sizeof(float));
            }
            for(int h=0;h<16;++h) {
                int base=(h/2)*width*128;
                rotary(q+h*128,w.qn,c+t*64,s+t*64);
                attn(q+h*128,k+base,v+base,a.context+t*2048+h*128,pos+1);
            }
        }
        project<T,compact>(w.out,a.context,a.temp,2048,D);
        for(int i=0;i<hidden;++i)a.x[i]+=a.temp[i];
        for(int t=0;t<T;++t)norm(a.x+t*D,w.post,a.temp+t*D,D);
        project<T,compact>(w.gate,a.temp,a.gate,D,6144);
        for(int t=0;t<T;++t)for(int i=0;i<3072;++i)a.act[t*3072+i]=-a.gate[t*6144+i];
        vvexpf(a.exp,a.act,&gates);
        for(int t=0;t<T;++t)for(int i=0;i<3072;++i){
            const float* p=a.gate+6144*t+i;
            a.act[t*3072+i]=(p[0]/(1.f+a.exp[t*3072+i]))*p[3072];
        }
        project<T,compact>(w.down,a.act,a.temp,3072,D);
        for(int i=0;i<hidden;++i)a.x[i]+=a.temp[i];
    }
    norm(a.x+(T-1)*D,gain,result,D);
}
}
extern "C" int voice_step(const Layer* layers,int count,const float* gain,const float* input,
        float* cache,int width,int start,int t,const float* c,const float* s,float* result) {
    if (!layers || !gain || !input || !cache || !c || !s || !result || (t!=1 && t!=2)
        || (count!=28 && count!=5) || width<1 || width>limit || start<0 || start>width-t) return -1;
    if(t==1)run<1>(layers,count,gain,input,cache,width,start,c,s,result);
    else run<2>(layers,count,gain,input,cache,width,start,c,s,result);
    return 0;
}
extern "C" int voice_pack(const H* input,Packed* output,int size){
    if(!input || !output || size<=0 || size>6144*1024 || size%8192!=0)return -1;
    Convert r{input,output};
    dispatch_apply_f(size/8192,DISPATCH_APPLY_AUTO,&r,convertRows);
    return 0;
}
extern "C" int voice_sub(const Layer* layers,int count,const float* gain,const float* input,
        float* cache,int width,int start,int t,const float* c,const float* s,float* result) {
    if (!layers || !gain || !input || !cache || !c || !s || !result || (t!=1 && t!=2)
        || count!=5 || width<1 || width>limit || start<0 || start>width-t) return -1;
    if(t==1)run<1,true>(layers,count,gain,input,cache,width,start,c,s,result);
    else run<2,true>(layers,count,gain,input,cache,width,start,c,s,result);
    return 0;
}

// Optional resident 8-bit acoustic projection. There are no saved weight
// files. Decode reuses the same dot product as the five-layer predictor.
// Prefill expands only the row tile consumed by this Accelerate call.
namespace {
struct PrefillPacked {
    const Packed* w;
    const float* x;
    float* y;
    int n,rows,b;
};
static void packedPrompt(void* arg,size_t i) {
    const auto& p=*static_cast<const PrefillPacked*>(arg);
    const int offset=int(i)*64;
    const int nr=std::min(64,p.rows-offset);
    static thread_local std::vector<float> buf;
    buf.resize(nr*p.n);
    const auto* w=p.w+offset*(p.n/groupSize);
    for(int j=0;j<nr*p.n/groupSize;j++){
        const auto d=w[j].d;
        float* dst=buf.data()+j*groupSize;
        for(int k=0;k<groupSize;k+=8){
            auto q=vmovl_s8(vld1_s8(w[j].q+k));
            auto a=vcvtq_f32_s32(vmovl_s16(vget_low_s16(q)));
            auto b=vcvtq_f32_s32(vmovl_high_s16(q));
            vst1q_f32(dst+k,vmulq_n_f32(a,d));
            vst1q_f32(dst+k+4,vmulq_n_f32(b,d));
        }
    }
    cblas_sgemm(CblasRowMajor,CblasNoTrans,CblasTrans,p.b,nr,p.n,
                1.f,p.x,p.n,buf.data(),p.n,0.f,p.y+offset,p.rows);
}
}

extern "C" int voice_prompt_q8(const Packed* w,const float* x,float* y,int n,int rows,int b){
    if(!w||!x||!y||(n!=1024&&n!=2048&&n!=3072)||rows<1||rows>6144||b<1||b>512)return -1;
    PrefillPacked p{w,x,y,n,rows,b};
    dispatch_apply_f((rows+63)/64,DISPATCH_APPLY_AUTO,&p,packedPrompt);
    return 0;
}

extern "C" int voice_main_q8(const Layer* layers,int count,const float* gain,const float* input,
        float* cache,int width,int start,int t,const float* c,const float* s,float* result) {
    if (!layers || !gain || !input || !cache || !c || !s || !result || (t!=1 && t!=2)
        || count!=28 || width<1 || width>limit || start<0 || start>width-t) return -1;
    if(t==1)run<1,true>(layers,count,gain,input,cache,width,start,c,s,result);
    else run<2,true>(layers,count,gain,input,cache,width,start,c,s,result);
    return 0;
}
