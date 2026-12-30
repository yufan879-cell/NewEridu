// Inverse joint transforms in illustration space. Control weights are authored per outfit.
// A zero pose samples the original directly, without replacing eyebrows or the iris.
let portraitShader = """
    float2 turn(float2 p, float2 pivot, float a) {
        float2 d=p-pivot;
        float sn=sin(a), cs=cos(a);
        return pivot+float2(d.x*cs-d.y*sn,d.y*cs+d.x*sn);
    }
    float2 pairAt(constant float *k, int i) { return float2(k[i],k[i+1]); }
    float faceLine(float2 v, float2 a, float2 b, float r, float feather) {
        float2 d=b-a;
        float2 foot=a+d*saturate(dot(v-a,d)/max(.00001,dot(d,d)));
        return 1.-smoothstep(r,r+feather,length(v-foot));
    }
    float twinkle(float2 v, float r) {
        float2 a=sqrt(abs(v)/r);
        return 1.-smoothstep(.95,1.18,a.x+a.y);
    }
    // Keep the peach and pink tones of the actual drawing. Reject samples
    // inside the painted lip, the underside of the bangs or an open mouth.
    float3 complexion(float3 a, float3 b) {
        float3 light=mix(b,a,smoothstep(.48,.77,dot(a,float3(.3,.59,.11))));
        float ok=smoothstep(.45,.8,light.r)*smoothstep(-.13,.025,light.r-light.b);
        return mix(float3(.995,.902,.853),light,ok);
    }
    // The same displacements and cell boundaries used by PortraitSurface.
    float4 originalArt(float2 p, float2 size, texture2d<float> art, constant float4 *u, constant float *k, device const float2 *offsets) {
        constexpr sampler s(filter::linear,mip_filter::linear,address::clamp_to_zero);
        float blink=u[4].x;
        float2 gaze=u[2].zw;
        float grin=u[7].w;
        float talk=(k[56]>.5) ? 0. : u[8].x, widen=u[8].y, brow=u[8].z;
        float2 head=pairAt(k,19);
        float2 face=pairAt(k,12)-float2(0.,head.y*.27);
        float2 grid=u[15].zw;
        if (grid.x>1. && grid.y>1.) {
            float2 cell=saturate(p/size)*(grid-1.);
            int2 base=min(int2(cell),int2(grid)-2);
            float2 f=cell-float2(base);
            int stride=int(grid.x);
            int i=base.y*stride+base.x;
            p+=mix(mix(offsets[i],offsets[i+1],f.x),mix(offsets[i+stride],offsets[i+stride+1],f.x),f.y);
        }
        float2 pixel=p/size*float2(art.get_width(),art.get_height());
        float lod=max(0.,log2(max(.01,max(length(dfdx(pixel)),length(dfdy(pixel)))))-.26);
        if (length((p-face)/head)>1.70) return art.sample(s,p/size,level(lod));
        float2 mouth=pairAt(k,12);
        float ca=cos(k[15]),sa=sin(k[15]);
        float2 axis=float2(ca,sa), normal=float2(-sa,ca);
        int em=int(u[6].w);
        float fx=(em>=1 && em<=27 ? saturate(u[14].x) : 0.);
        float phase=saturate(u[14].y);
        float beat=sin(phase*18.84956);
        float eyeUnit=max(1.,distance(pairAt(k,0),pairAt(k,2))*.5);
        float2 leftEye=(pairAt(k,0)+pairAt(k,2))*.5;
        float2 rightEye=k[8]>k[6] ? (pairAt(k,6)+pairAt(k,8))*.5 : leftEye;
        float2 center=(leftEye+rightEye)*.5;
        float2 local=(p-center)/eyeUnit;
        // Blow the cheeks outwards in their own coordinate frame. The nose
        // and lip seam remain pinned, and the second cheek fills a beat later.
        if(fx>.001 && em==8) {
            for(int j=0;j<=6;j+=6) {
                if(k[j+2]<=k[j]) continue;
                float2 e=j==0 ? leftEye:rightEye;
                float2 cheek=mix(e,mouth,.64)+axis*(j==0 ? -1. : 1.)*eyeUnit*1.21;
                float2 v=float2(dot(p-cheek,axis),dot(p-cheek,normal))/eyeUnit;
                float pins=smoothstep(.91,1.67,distance(p,e)/eyeUnit)
                          *smoothstep(1.02,1.85,distance(p,mouth)/eyeUnit);
                float puff=bell(v,float2(1.34,1.07))*fx*pins*(.34+.048*beat);
                p-=eyeUnit*puff*(axis*(j==0 ? -1. : 1.)+normal*.25);
            }
        }
        float2 mv=float2(dot(p-mouth,axis),dot(p-mouth,normal))/k[14];
        float smile=clamp(grin,-1.16,1.22);
        float skew=clamp(u[11].w,-1.25,1.25);
        float open=saturate(talk);
        float nativeDepth=max(.0,k[16]/k[14]);
        float fade=(k[56]>.5) ? 0. : 1.-smoothstep(.79,1.92,length(mv/float2(1.,max(1.,nativeDepth))));
        float corner=clamp(mv.x,-1.,1.);
        float smileShift=smile*(corner*corner*.29-.08)+skew*corner*.14;
        // Opening a painted seam by stretching it makes two lip contours.
        // Use a common aperture for voiced frames and expressions. Preserve
        // already-open source mouths on ordinary speech (e.g. 袖边).
        float seam=1.-smoothstep(.34,.57,nativeDepth);
        float lipMix=max(fx,seam*smoothstep(.015,.46,open));
        float2 uv=p+fade*k[14]*(1.-lipMix)*(normal*(smileShift-mv.y*open*.28)-axis*mv.x*smile*.095);
        float4 col=art.sample(s,uv/size,level(lod));
        // Rebuild only the small, calibrated lip patch. The curves share a
        // pair of corners. Teeth and tongue are clipped by both lip contours.
        if(lipMix>.001 && k[56]<.5) {
            float base=clamp(k[14],eyeUnit*.46,eyeUnit*.82);
            float2 lip=mv*(k[14]/base);
            float2 oldSize=float2(max(1.22,k[14]/base+.34),max(.69,k[16]/base+.35));
            if(abs(lip.x)<2.3 && abs(lip.y)<max(2.,oldSize.y*1.3)) {
                float2 sampleAt=mouth-axis*(base*.48)-normal*max(base*.80,k[16]*1.32);
                float3 above=art.sample(s,sampleAt/size,level(min(lod+.2,2.))).rgb;
                float3 beside=art.sample(s,(mouth+axis*1.48*base)/size,level(min(lod+.15,2.))).rgb;
                float3 otherSide=art.sample(s,(mouth-axis*1.48*base)/size,level(min(lod+.15,2.))).rgb;
                float3 sides=mix(complexion(otherSide,above),complexion(beside,above),smoothstep(-1.4,1.4,lip.x));
                float3 skin=mix(complexion(above,sides),sides,smoothstep(-.86,.56,lip.y));
                float3 ink=mix(float3(.345,.112,.176),skin*.38,.23);
                float roundLip=(em==5 || em==13 || em==15 || em==16 || em==17 ||
                                em==18 || em==20 || em==21 || em==25) ? fx : 0.;
                float width=mix(.92+abs(smile)*.21,.42+.27*open,roundLip);
                if(em==8) width=mix(width,.64,fx);
                if(em==2 || em==27) width+=.15*fx;
                if(em==14 || em==24) width=mix(width,.77,fx);
                float x=clamp(lip.x/width,-1.,1.);
                float arch=saturate(1.-x*x);
                float curve=smile*(.38*arch-.19)-skew*x*.185;
                if(em==8 || em==9 || em==10 || em==24) {
                    curve+=fx*.092*cos(x*5.7+beat*.38)*arch;
                }
                if(em==11 || em==12) curve*=1.-.74*fx;
                float gap=open*(.47+.18*roundLip);
                float edge=mix(arch,sqrt(arch),roundLip*.82+.1);
                float roof=curve-(gap*(.61+.4*roundLip)+max(0.,smile)*gap*.48)*edge;
                float floorY=curve+gap*1.26*edge;
                float sd=max(max(roof-lip.y,lip.y-floorY),abs(lip.x)-width);
                float border=1.-smoothstep(.036,.137,sd);
                float fill=1.-smoothstep(-.093,-.016,sd);
                float3 cavity=mix(float3(.345,.085,.154),float3(.655,.182,.248),smoothstep(-.54,.48,lip.y));
                float tongue=smoothstep(floorY-gap*.94,floorY-gap*.94+.12,lip.y-.19*x*x);
                cavity=mix(cavity,float3(.967,.437,.494),tongue);
                if(em==1 || em==2 || em==7 || em==23 || em==27) {
                    float teeth=roof+gap*(em==7 ? 1.54:.53)*edge;
                    cavity=mix(cavity,float3(1.,.941,.886),fx*(1.-smoothstep(teeth,teeth+.09,lip.y)));
                }
                float3 drawn=mix(ink,cavity,fill);
                float patch=length(lip/oldSize);
                float remove=(1.-smoothstep(.91,1.23,patch))*smoothstep(.0,.69,lipMix);
                float3 clean=mix(col.rgb,skin*col.a,remove);
                float sheen=bell(lip-float2(-.10,floorY+.196),float2(.38,.081));
                clean=mix(clean,float3(1.,.995,.968)*col.a,sheen*.34*lipMix);
                col.rgb=mix(clean,drawn*col.a,border*.96*smoothstep(.0,.78,lipMix));
            }
        }
        for(int j=0; j<=6; j+=6) {
            float2 first=pairAt(k,j), last=pairAt(k,j+2);
            float halfW=distance(first,last)*.5;
            if (halfW<.5) continue;
            float2 eye=(first+last)*.5;
            if(distance(p,eye)>halfW*(fx>.001 ? 3.15:2.45)) continue;
            float2 tangent=(last-first)/max(1.,2.*halfW);
            float2 down=float2(-tangent.y,tangent.x);
            float2 q=float2(dot(p-eye,tangent),dot(p-eye,down))/halfW;
            float sideSign=(j==0 ? 1.:-1.);
            float cover=1.-smoothstep(.85,1.23,abs(q.x));
            float sweep=(k[8]<=k[6] && nativeDepth>1.2) ? smoothstep(.0,.75,q.x) : .0;
            float arcX=q.x/(1.+.36*sweep);
            float arch=sqrt(saturate(1.-arcX*arcX*.91));
            float up=max(.08,k[j+4]/halfW), low=max(.08,k[j+5]/halfW);
            float close=saturate(max(blink,j==0 ? u[12].x:u[12].y));
            float eyebrow=clamp(brow+(j==0 ? u[12].z:u[12].w),-1.4,1.4);
            // Define the opening in each painted eye's own tangent frame.
            // Both lids travel to the same curve. Even on a narrow, angled
            // eye, the iris can only be revealed between those two curves.
            float stretch=1.+.23*clamp(widen,0.,1.44)*(1.-close);
            float tilt=.16*eyebrow*sideSign*clamp(q.x,-1.,1.)*(1.-close);
            float top=tilt-up*arch*stretch, bottom=tilt+low*arch*stretch;
            float resting=arch*(low*.49-smile*.34);
            if(em==2 || em==23) resting=mix(resting,-.34*arch+.05,fx);
            float closure=clamp(resting,-.91*up*arch,.93*low*arch)+tilt;
            float edge=mix(top,closure,close);
            float below=mix(bottom,closure,close);
            float eyeShape=cover*(1.-smoothstep(.65,1.22,abs(q.y)));
            float2 anchor=p+down*halfW*eyeShape*((q.y-tilt)/stretch-q.y);
            // Shift the drawn brow and its fold together, feathering out below
            // the brow bone to avoid dragging the iris or the tips of the hair.
            float browMask=fx*bell(q+float2(0.,up+.62),float2(1.09,.54))
                        *(1.-smoothstep(-up-.40,-up+.04,q.y));
            float browRise=(em==16 || em==14 || em==27 || em==15) ? .18:0.;
            float browOffset=clamp(browRise-eyebrow*(.14+.30*q.x*sideSign),-.38,.38);
            anchor+=down*halfW*browMask*browOffset;
            // Use the same projected gaze for texture, highlight and effects.
            // The original gaze is in illustration coordinates, which differ
            // from the eyelid axes by up to about 40 degrees on side views.
            float2 look=float2(dot(gaze,tangent),dot(gaze,down));
            look=clamp(look,float2(-1.),float2(1.))*float2(.245,min(.15,.19*(up+low)));
            float2 irisCenter=float2(0.,(low-up)*.34);
            float iris=(1.-smoothstep(.30,1.,abs(q.x)))
                       *(1.-smoothstep(.16,.72,abs(q.y-irisCenter.y)));
            anchor-=(tangent*look.x+down*look.y)*iris*halfW;
            float4 sampleEye=art.sample(s,anchor/size,level(lod));
            float area=cover*(1.-smoothstep(.85,1.30,abs(q.y)));
            col=mix(col,sampleEye,max(area,saturate(2.4*browMask)));
            // The swept inner lash in 袖边 extends past the iris landmark.
            // Follow that taper separately without crossing the outer bangs.
            float innerLash=k[43]*smoothstep(.50,.95,q.x*sideSign)*smoothstep(.02,.4,q.y);
            float lashX=abs(q.x)-.49*sweep-.19*innerLash;
            float lashTop=min(top,-up*(.61+.39*arch))-.20*sweep;
            float tall=smoothstep(.82,1.14,up+low);
            float lashBottom=mix(bottom,max(bottom,low*(.85+.15*arch)),tall);
            float inside=(1.-smoothstep(.96,1.23,lashX))*smoothstep(lashTop-.47,lashTop-.18,q.y)
                       *(1.-smoothstep(lashBottom+.16,lashBottom+.39,q.y));
            float aperture=smoothstep(edge-.042,edge+.054,q.y)
                          *(1.-smoothstep(below-.037,below+.062,q.y))
                          *(1.-smoothstep(.85,.99,close));
            if(close>.002 && inside>.001) {
                // Borrow local cheek colour, avoiding bangs that overlap an outside corner.
                float2 patch=eye+down*halfW*(low+.39)+tangent*halfW*(q.x*.26+sideSign*.25);
                float3 skin=art.sample(s,patch/size,level(min(lod,1.))).rgb;
                float3 mid=art.sample(s,(mouth-float2(0.,head.y*.115))/size,level(min(lod,1.))).rgb;
                skin=complexion(skin,mid);
                float blend=smoothstep(.0,.22,close);
                float wing=.064+.085*max(0.,-sideSign*q.x);
                float taper=1.-smoothstep(.75,1.15,q.x*sideSign-.32*sweep);
                float line=(1.-smoothstep(wing*.51,wing+.062,abs(q.y-edge)))
                           *(1.-smoothstep(.85,1.23,lashX))*taper;
                float3 ink=mix(float3(.125,.066,.108),skin*.28,.42);
                float crease=1.-smoothstep(.015,.075,abs(q.y-mix(top,edge,.52)+.15));
                float shadow=.045*crease+.047*(1.-smoothstep(-up,low,q.y));
                // Erase the old lash and draw its moving replacement in
                // one pass. The previous second erase was overwritten by
                // the first lid sample during partial closure.
                float3 lid=mix(col.rgb,skin*(1.-shadow)*col.a,(1.-aperture)*blend);
                col.rgb=mix(col.rgb,mix(lid,ink*col.a,line*blend),inside);
            }
            float2 pupil=q-look-irisCenter;
            float2 glintOffset=pupil-float2(-.13,-.13);
            float light=bell(glintOffset,float2(.115,.15));
            float wet=bell(q-float2(-sideSign*.48,low*.79+.07),float2(.42,.085));
            col.rgb=mix(col.rgb,col.a*float3(1.,.96,.89),saturate((u[13].x*.64*light*aperture+u[13].y*.72*wet)*(1.-close)));
            float warmth=bell(q-float2(-sideSign*.15,low+.48),float2(1.03,.51));
            float cheekMask=smoothstep(.32,.81,col.r)*smoothstep(-.12,.04,col.r-col.b);
            col.rgb=mix(col.rgb,float3(1.,.40,.49)*col.a,u[6].x*.36*warmth*cheekMask);
            if(fx<.001) continue;
            float2 rim=float2(-sideSign*.52,low*.87);
            float3 ink=float3(.175,.095,.159);
            float3 white=float3(1.,.995,.972);
            float openness=1.-smoothstep(.36,.88,close);
            // Use the existing lash line when the requested effect is
            // confined to the iris. The surrounding eyeshadow stays intact.
            if(em==14 || em==27 || em==1 || em==23) {
                float flare=.84+.16*sin(phase*19.+sideSign*1.48);
                float radius=(em==14 ? .64 : em==27 ? .37 : .20)*flare;
                float2 cp=turn(pupil-float2(-.08,-.04),float2(0.),.11*beat);
                float star=twinkle(cp,radius);
                float second=twinkle(cp-float2(.31,.16),.20*flare);
                float glow=bell(cp,float2(.43,.40))*float(em==14 || em==27);
                float amt=u[13].x*openness*aperture*fx;
                col.rgb=mix(col.rgb,float3(1.,.72,.13)*col.a,amt*glow*.54);
                col.rgb=mix(col.rgb,white*col.a,amt*saturate(star+second));
            }
            // Ink displaced cartoon eyes over a sampled skin patch, never
            // painting an eye where a rig specifies a hidden second eye.
            if(em==13 || em==24 || em==25 || em==18 || em==17 || em==16) {
                float3 cheek=art.sample(s,(eye+halfW*(down*(low+.43)+tangent*sideSign*.21))/size,level(min(lod,1.))).rgb;
                float3 mid=art.sample(s,(mouth-normal*eyeUnit*.78)/size,level(min(lod,1.))).rgb;
                float3 skin=mix(complexion(cheek,mid),complexion(mid,cheek),.42);
                skin*=1.-.037*(1.-smoothstep(-up,low,q.y));
                float erase=(1.-smoothstep(1.,1.30,lashX))*smoothstep(lashTop-.50,lashTop-.24,q.y)
                         *(1.-smoothstep(lashBottom+.19,lashBottom+.46,q.y));
                float2 v=pupil;
                float3 tint=ink;
                float mark=0.;
                float base=1.;
                if(em==13) {
                    // Compressed, glossy bead eyes. Watch the glance move
                    // across the *fixed* skin patch before it flicks back.
                    float d=length(v*float2(1.,.78));
                    mark=1.-smoothstep(.216,.288,d);
                    tint=mix(ink,white,.80*bell(v+float2(.072,.103),float2(.065,.078)));
                } else if(em==24) {
                    float2 spiral=(q-float2(0.,(low-up)*.27))*float2(1.,1.12);
                    float d=length(spiral);
                    float a=atan2(spiral.y,spiral.x);
                    float stepAngle=d*13.7-sideSign*a+phase*13.;
                    float stroke=1.-smoothstep(.52,1.18,abs(fract(stepAngle/6.283185+.5)-.5)*6.283185);
                    mark=max(1.-smoothstep(.022,.11,d),stroke*(1.-smoothstep(.53,.67,d)));
                } else if(em==25) {
                    float2 span=float2(.45,.35);
                    float2 flip=float2(-span.x,span.y);
                    mark=max(faceLine(v,-span,span,.078,.063),faceLine(v,-flip,flip,.078,.063));
                } else {
                    if(em==16) base=.87;
                    float2 z=v/float2(.61,clamp((up+low)*.5,.38,.65));
                    float d=length(z);
                    mark=1.-smoothstep(.95,1.09,d);
                    tint=mix(white,ink,smoothstep(.79,.93,d));
                    if(em==16) tint=mix(tint,ink,1.-smoothstep(.28,.43,d));
                    if(em==17) tint=mix(tint,ink,.45*(1.-smoothstep(.08,.22,d)));
                    if(em==18) tint=mix(white,float3(.57,.55,.73),smoothstep(.66,1.12,d)*.79);
                }
                float3 clean=mix(col.rgb,col.a*skin,erase*base);
                col.rgb=mix(col.rgb,mix(clean,tint*col.a,mark),smoothstep(.0,.87,fx));
            }
            if(em==19 || em==20 || em==12 || em==18) {
                float tired=bell(q-float2(.0,low+.22),float2(.82,.28));
                col.rgb=mix(col.rgb,float3(.29,.20,.39)*col.a,tired*fx*(em==19 ? .31:.19));
            }
            if(em==4 || em==5 || em==6 || em==8 || em==9 || em==10 || em==27) {
                float2 c=q-float2(-sideSign*.12,low+.54);
                float hatch=abs(fract((c.x+.44*c.y)*2.95+.5)-.5);
                float strokes=(1.-smoothstep(.054,.15,hatch))*bell(c,float2(.64,.24));
                float skinMask=smoothstep(.36,.80,col.r)*smoothstep(-.06,.16,col.r-col.g);
                float mark=(em==5 ? .59:.40)*u[6].x*strokes*skinMask;
                col.rgb=mix(col.rgb,float3(.94,.226,.275)*col.a,mark);
                if(em==8) {
                    float spot=bell(c-float2(-sideSign*.40,.26),float2(.24,.11));
                    col.rgb=mix(col.rgb,white*col.a,fx*spot*.89*skinMask);
                }
            }
            if(em==9 || em==10 || em==20 || em==2) {
                // The meniscus swells first, then each eye sheds its own
                // drop. A thin, tapered streak stays behind the falling bead.
                float2 v=q-rim;
                float pool=bell(v-float2(sideSign*.13,.025),float2(.52,.128));
                float level=u[13].y;
                float takeoff=em==10 ? smoothstep(j==0 ? .26:.39,j==0 ? .77:.89,phase) : .0;
                float trail=takeoff*1.72;
                float2 flow=normalize(float2(.46*dot(normal,tangent)+.21*sideSign,1.));
                float2 drop=v-flow*(.093+trail);
                float radius=(em==9 ? .156:.204)+.023*beat;
                float d=length(drop*float2(1.,.78));
                float bead=1.-smoothstep(radius-.04,radius+.04,d);
                float stream=faceLine(v,float2(.0,.02),flow*trail,.036,.079)*takeoff;
                float shine=bell(drop+float2(.055,.078),float2(.074,.096));
                float outline=smoothstep(radius*.47,radius,d);
                float3 tint=mix(float3(.69,.922,1.),float3(.30,.62,.87),outline);
                col.rgb=mix(col.rgb,tint*col.a,level*saturate(pool+bead*.92+stream*.58));
                col.rgb=mix(col.rgb,white*col.a,level*saturate(shine*1.4+pool*.70));
            }
            if(em==12) {
                // A descending, uneven shadow and a set of tapered stress
                // lines on the temple, stopping before the cheek and lips.
                float2 f=float2(q.x*sideSign,q.y);
                float lineX=(f.x+.84)*3.51;
                float slot=floor(lineX+.5);
                float d=abs(fract(lineX+.5)-.5);
                float progress=smoothstep(.09,.40,phase);
                float end=-.14-.20*sin(slot*2.6)-1.53*(1.-progress);
                float band=smoothstep(-1.98,-1.30,f.y)*(1.-smoothstep(-.75,.24,f.y));
                float lines=1.-smoothstep(.048,.14,d);
                lines*=smoothstep(-1.54,-1.18,f.y)*(1.-smoothstep(end-.28,end,f.y));
                lines*=smoothstep(-1.19,-.90,f.x)*(1.-smoothstep(.16,.44,f.x));
                float shadow=band*(1.-smoothstep(.81,1.65,abs(f.x)));
                col.rgb=mix(col.rgb,float3(.114,.087,.225)*col.a,fx*saturate(shadow*.37+lines*.56));
            }
            if(em==7 || em==8 || em==9 || em==15 || em==22 || em==23) {
                float inner=q.x*sideSign;
                float target=-up-.43-.18*(1.-inner*inner)+.29*eyebrow*inner-browRise*.71;
                float line=abs(q.y-target);
                float taper=1.-smoothstep(.51,1.03,abs(inner-.06));
                float browInk=(1.-smoothstep(.014,.104,line))*taper;
                float skin=smoothstep(.37,.77,col.r)*smoothstep(-.04,.10,col.r-col.b);
                col.rgb=mix(col.rgb,ink*col.a,browInk*skin*fx*min(.62,abs(eyebrow)*.54));
            }
        }
        if(fx>.001 && em==17) {
            // The freeze spreads from brow to chin and branches at the temple.
            float mask=1.-smoothstep(.69,1.26,length((p-face)/head));
            float2 v=float2(dot(p-leftEye,axis),dot(p-leftEye,normal))/eyeUnit;
            float ttl=smoothstep(.09,.36,phase);
            float line=faceLine(v,float2(-1.6,-2.04),float2(-.86,-1.44),.022,.057);
            line=max(line,faceLine(v,float2(-.86,-1.44),float2(-1.04,-.84),.018,.062));
            line=max(line,faceLine(v,float2(-1.04,-.84),float2(-.54,-.51),.009,.049));
            line=max(line,faceLine(v,float2(-1.04,-.84),float2(-1.56,-.55),.008,.041));
            float2 z=(p-rightEye)/eyeUnit;
            float branch=faceLine(z,float2(.85,.61),float2(.52,1.27),.019,.049);
            branch=max(branch,faceLine(z,float2(.52,1.27),float2(.75,1.50),.016,.046));
            branch=max(branch,faceLine(z,float2(.75,1.50),float2(.29,2.),.011,.035));
            float cracks=max(line,branch*ttl);
            float luma=dot(col.rgb,float3(.29,.60,.11));
            float3 stone=float3(.82,.85,.95)*luma+float3(.048,.051,.064)*col.a;
            stone=mix(stone,float3(.14,.14,.205)*col.a,cracks*.77);
            float freeze=1.-smoothstep(-2.34+9.*ttl,-1.1+9.*ttl,local.y);
            col.rgb=mix(col.rgb,stone,mask*freeze*fx);
        }
        if(fx>.001 && em==18 && k[56]<.5) {
            // A little wisp leaves the open mouth and drifts out along
            // the visible cheek. Its tail stays attached until the release.
            float signX=mouth.x>center.x ? 1.:-1.;
            float2 v=(p-mouth)/eyeUnit;
            v.x*=signX;
            float rise=smoothstep(.14,.89,phase);
            float2 ghost=float2(.29+1.81*rise,-.10-1.39*rise);
            float2 z=v-ghost;
            float t=saturate(dot(v,ghost)/max(.01,dot(ghost,ghost)));
            float wave=.13*sin(6.283185*t+beat)*sin(t*3.14159);
            float d=length(v-t*ghost-float2(.0,wave));
            float tail=1.-smoothstep(.056+.21*t,.14+.21*t,d);
            float blob=1.-smoothstep(.37,.50,length(z*float2(.91,.84)));
            float shape=max(tail,blob);
            float pair=length(float2(abs(z.x)-.146,z.y+.093)*float2(1.,.48));
            float detail=1.-smoothstep(.041,.084,pair);
            float3 tint=mix(float3(.55,.65,.88),float3(.96,.995,1.),shape);
            tint=mix(tint,float3(.19,.15,.29),detail);
            col.rgb=mix(col.rgb,tint*col.a,fx*shape*.90*smoothstep(.15,.42,phase));
        }
        return col;
    }
    """
