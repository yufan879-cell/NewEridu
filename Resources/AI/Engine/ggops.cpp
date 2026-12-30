// CPU tensor operations for this local qwen35 GGUF. Apple Silicon, Accelerate and GCD.
#define ACCELERATE_NEW_LAPACK
#include <Accelerate/Accelerate.h>
#include <dispatch/dispatch.h>
#include <cstdlib>
#include <arm_neon.h>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>
#include <cstdlib>
using U=uint8_t;
static inline float half(const U* p){__fp16 v; memcpy(&v,p,2);return float(v);}
static inline size_t stride(int t,int n){return t==12 ? (n/256)*144 : (t==8 ? (n/32)*34 : n*4);}
static inline int sc(const U* s,int j){return j<4?s[j]&63:((s[j+4]&15)|((s[j-4]>>6)<<4));}
static inline int mn(const U* s,int j){return j<4?s[j+4]&63:((s[j+4]>>4)|((s[j]>>6)<<4));}
static inline void emit8(float* y,int16x8_t a,float d,float negmin){
    const auto b=vdupq_n_f32(negmin);
    vst1q_f32(y,vfmaq_n_f32(b,vcvtq_f32_s32(vmovl_s16(vget_low_s16(a))),d));
    vst1q_f32(y+4,vfmaq_n_f32(b,vcvtq_f32_s32(vmovl_high_s16(a)),d));
}
static inline void emit16(float* y,int8x16_t q,float d,float negmin){
    emit8(y,vmovl_s8(vget_low_s8(q)),d,negmin);emit8(y+8,vmovl_high_s8(q),d,negmin);
}
static void unpack(const U* p,int t,int n,float* y){
    if(t==0){memcpy(y,p,4*n);return;}
    if(t==8){
        for(int j=0;j<n;j+=32,p+=34){
            const float d=half(p);
            emit16(y+j,vld1q_s8((const int8_t*)p+2),d,0);
            emit16(y+j+16,vld1q_s8((const int8_t*)p+18),d,0);
        }
        return;
    }
    for(int j=0;j<n;j+=256,p+=144){
        const float d=half(p),m=-half(p+2);const U* s=p+4;
        for(int g=0;g<8;g+=2){
            float dl=d*sc(s,g),dh=d*sc(s,g+1),ml=m*mn(s,g),mh=m*mn(s,g+1);
            for(int a=0;a<32;a+=16){
                auto q=vld1q_u8(p+16+g*16+a);
                emit16(y+j+32*g+a,vreinterpretq_s8_u8(vandq_u8(q,vdupq_n_u8(15))),dl,ml);
                emit16(y+j+32*g+32+a,vreinterpretq_s8_u8(vshrq_n_u8(q,4)),dh,mh);
            }
        }
    }
}
extern "C" void ggread(const U* w,int t,int n,int r,const int64_t* idx,float* out){
    size_t bytes=stride(t,n);
    for(int i=0;i<r;++i)unpack(w+(idx?idx[i]:i)*bytes,t,n,out+(size_t)i*n);
}
// Per-32 activation scaling, with exact sums for Q4 affine offsets.
struct Act {
    std::vector<int8_t> q;
    std::vector<float> d, sum;
    Act(const float* x,int n):q(n),d(n/32),sum(n/32){
        for(int i=0;i<n;i+=32){
            auto s=vdupq_n_f32(0),a=s;
            for(int j=0;j<32;j+=4){auto v=vld1q_f32(x+i+j);s=vaddq_f32(s,v);a=vmaxq_f32(a,vabsq_f32(v));}
            float k=std::max(vmaxvq_f32(a)*(1.f/127),1.e-20f);d[i/32]=k;float inv=1.f/k;
            int isum=0;
            for(int j=0;j<32;j+=16){
                auto quant=[&](int off){return vmovn_s32(vcvtnq_s32_f32(vmulq_n_f32(vld1q_f32(x+i+j+off),inv)));};
                auto pack=[&](int off){return vmovn_s16(vcombine_s16(quant(off),quant(off+4)));};
                auto v=vcombine_s8(pack(0),pack(8));
                vst1q_s8(q.data()+i+j,v);isum+=vaddlvq_s8(v);
            }
            sum[i/32]=isum*k;
        }
    }
};
static inline int32x4_t dots(int8x16_t a,int8x16_t b,const int8_t* x){
    return vdotq_s32(vdotq_s32(vdupq_n_s32(0),a,vld1q_s8(x)),b,vld1q_s8(x+16));
}
static inline float32x4_t sums4(int32x4_t a,int32x4_t b,int32x4_t c,int32x4_t d){
    return vcvtq_f32_s32(vpaddq_s32(vpaddq_s32(a,b),vpaddq_s32(c,d)));
}
static inline float dot8(const U* p,const Act& a,int n){
    auto acc=vdupq_n_f32(0);
    for(int j=0;j<n/32;j+=4,p+=136){
        auto block=[&](int g){const int8_t* b=(const int8_t*)p+34*g+2;return dots(vld1q_s8(b),vld1q_s8(b+16),a.q.data()+(j+g)*32);};
        auto s=sums4(block(0),block(1),block(2),block(3));
        float32x4_t d={half(p),half(p+34),half(p+68),half(p+102)};
        acc=vfmaq_f32(acc,vmulq_f32(d,vld1q_f32(a.d.data()+j)),s);
    }
    return vaddvq_f32(acc);
}
static inline float dot4(const U* p,const Act& a,int n){
    auto acc=vdupq_n_f32(0);
    for(int j=0;j<n/32;j+=8,p+=144){
        const U* s=p+4;const float dh=half(p),mh=half(p+2);
        #pragma clang loop unroll(full)
        for(int g=0;g<8;g+=4){
            auto block=[&](int k){
                const U* b=p+16+32*(k/2);
                auto bits=[&](const U* pos){auto v=vld1q_u8(pos);return vreinterpretq_s8_u8((k&1)?vshrq_n_u8(v,4):vandq_u8(v,vdupq_n_u8(15)));};
                return dots(bits(b),bits(b+16),a.q.data()+(j+k)*32);
            };
            auto q=sums4(block(g),block(g+1),block(g+2),block(g+3));
            int32x4_t scales={sc(s,g),sc(s,g+1),sc(s,g+2),sc(s,g+3)};
            int32x4_t mins={mn(s,g),mn(s,g+1),mn(s,g+2),mn(s,g+3)};
            auto scale=vmulq_n_f32(vcvtq_f32_s32(scales),dh);
            auto lo=vmulq_n_f32(vcvtq_f32_s32(mins),mh);
            acc=vfmaq_f32(acc,q,vmulq_f32(scale,vld1q_f32(a.d.data()+j+g)));
            acc=vfmsq_f32(acc,lo,vld1q_f32(a.sum.data()+j+g));
        }
    }
    return vaddvq_f32(acc);
}
struct Job {const U* w; int t,n,r,b,tile; const float* x; float* y; const Act* a;};
static void task(void* ctx,size_t j){
    const Job& z=*(Job*)ctx;
    int start=int(j)*z.tile, rows=std::min(z.tile,z.r-start),n=z.n;
    size_t bytes=stride(z.t,n);
    const U* p=z.w+start*bytes;
    float* out=z.y+start;
    if(z.a){
        if(z.t==8)for(int k=0;k<rows;++k,p+=bytes)out[k]=dot8(p,*z.a,n);
        else for(int k=0;k<rows;++k,p+=bytes)out[k]=dot4(p,*z.a,n);
    }else{
        static thread_local std::vector<float> tmp;
        tmp.resize((size_t)rows*n);
        for(int k=0;k<rows;++k,p+=bytes)unpack(p,z.t,n,tmp.data()+k*n);
        cblas_sgemm(CblasRowMajor,CblasNoTrans,CblasTrans,z.b,rows,n,1.f,z.x,n,tmp.data(),n,0.f,out,z.r);
    }
}
// Eco constrains the work submitted by the quantized GEMV path as well
// as PyTorch's own intra-op threads. GCD still manages worker lifetimes.
struct Lane { Job* job; size_t lanes, count; };
static void run_lane(void *ctx,size_t lane){
    Lane& group=*static_cast<Lane*>(ctx);
    for(size_t i=lane;i<group.count;i+=group.lanes) task(group.job,i);
}
static void apply(Job& job){
    static const bool eco = std::getenv("ERIDU_ECO") != nullptr;
    size_t count=(job.r+job.tile-1)/job.tile;
    if(count==1){ task(&job,0); return; }
    if(!eco){ dispatch_apply_f(count,DISPATCH_APPLY_AUTO,&job,task); return; }
    Lane group{&job,std::min<size_t>(count,3),count};
    dispatch_apply_f(group.lanes,DISPATCH_APPLY_AUTO,&group,run_lane);
}
extern "C" void gglinear(const U* w, int t, int n, int r, int b, const float* x,float* y){
    const int tile=b==1?64:128;
    Job z{w,t,n,r,b,tile,x,y,nullptr};
    if(b==1){
        Act a(x,n);z.a=&a;
        apply(z);
    }else{
        apply(z);
    }
}
