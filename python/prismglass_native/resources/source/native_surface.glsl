// Prism Native 2.1: bounded, screen-space, two-interface optical surface.
// This is deliberately a UI material approximation, not the original closed
// volume path tracer. Geometry produces the normal and Fresnel response;
// highlights are reflected light, not a painted bright band or a dark border.
//
// A local slab sums its repeated front/back Fresnel energy as a geometric
// series. A spatially varying lens would bend each later bounce differently;
// that expensive effect is approximated here by the first pair of interfaces.
// Parent carrier pixels are premultiplied optical radiance WITHOUT backdrop.
// The child resolves that carrier over the backdrop exactly once, then emits
// its own covered optical color. It never samples already drawn siblings.
uniform vec4 uOpticalShape; // height/short side, shoulder/short side, crown, rear
uniform float uRenderQuality; // -1 eco, 0 balanced, 1 high (four edge samples)

vec4 nativeCap(vec2 p,float radius,float height,float shoulder){
  vec2 halfSize=gClosedGeometry.halfSize;
  vec4 face=faceField(p,radius);
  float q=clamp(face.x,0.,1.);
  // A continuous rounded-rectangle dome has no SDF shoulder/face join and no
  // nearest-edge diagonal seam. The broad cap of a button uses power near 1;
  // a large carrier uses a higher power and therefore a quieter, flatter face.
  // Regularizing the square root bounds the edge slope without adding a bevel.
  float power=clamp(gClosedGeometry.smallSide/(2.*shoulder),1.,6.);
  float powered=pow(q,power);
  float epsilon=.14;
  float root=sqrt(max(.000001,1.-powered+epsilon*epsilon));
  float normalization=sqrt(1.+epsilon*epsilon)-epsilon;
  float roll=(root-epsilon)/normalization;
  float derivative=-.5*power*pow(max(.000001,q),power-1.)/(root*normalization);
  vec2 rollGradient=face.yz*derivative;
  vec2 normalized=clamp(p/gClosedGeometry.safeHalfSize,vec2(-1.),vec2(1.));
  vec2 arch=1.-normalized*normalized;
  float crown=clamp(uOpticalShape.z,0.,.35);
  float lift=1.+crown*arch.x*arch.y;
  vec2 liftGradient=-2.*crown*normalized*arch.yx/gClosedGeometry.safeHalfSize;
  // Press shortens the height while the existing local displacement field
  // supplies the small liquid recoil. Input/text bounds stay native and fixed.
  float pressScale=1.-clamp(uFluid.x,0.,1.)*.12;
  float amplitude=height*pressScale;
  vec2 delta=normalized-(clamp(uTouch,vec2(0.),vec2(1.))-.5)*2.;
  float localRecoil=exp(-2.*dot(delta,delta));
  float recoil=clamp(uFluid.y,-.35,.35)*.18;
  float deform=1.+recoil*localRecoil;
  vec2 deformGradient=-4.*recoil*localRecoil*delta/gClosedGeometry.safeHalfSize;
  float z=amplitude*lift*roll*deform;
  vec2 gradient=amplitude*((liftGradient*roll+lift*rollGradient)*deform+lift*roll*deformGradient);
  return vec4(z,gradient,face.w);
}

vec3 nativeSource(vec2 screen,vec2 spectral,float roughness){
  vec3 sharp=vec3(1.),soft=vec3(1.);
  if(uPaper<.5){
    if(uRenderQuality<-.5||length(spectral)<.015){
      sharp=texture2D(uBackdrop,sampleUV(screen)).rgb;
    }else{
      sharp.r=texture2D(uBackdrop,sampleUV(screen+spectral)).r;
      sharp.g=texture2D(uBackdrop,sampleUV(screen)).g;
      sharp.b=texture2D(uBackdrop,sampleUV(screen-spectral)).b;
    }
    soft=texture2D(uSoft,sampleUV(screen)).rgb;
  }
  if(uNestedSurface>.5&&uCarrierRect.z>.5){
    vec4 carrier=uRenderQuality<-.5?carrierTexel(screen):filteredCarrier(screen,roughness*.35);
    sharp=sharp*(1.-carrier.a)+carrier.rgb;
    soft=soft*(1.-carrier.a)+carrier.rgb;
  }
  if(uSubstrateRect.z>.5){
    sharp=controlSubstrate(sharp,screen,.65);
    soft=controlSubstrate(soft,screen,2.4);
  }
  return pow(max(mix(sharp,soft,roughness),vec3(0.)),vec3(2.2));
}

vec3 nativeOpticalSample(vec2 entry,float radius,float height,float shoulder,
                         float roughness,float footprint){
  vec4 cap=nativeCap(entry,radius,height,shoulder);
  vec2 slope=vec2(-tan(uTilt.y*.14),tan(uTilt.x*.14));
  vec3 front=vec3(entry,cap.x+dot(entry,slope));
  vec3 normal=normalize(vec3(-cap.yz-slope,1.));
  vec3 incident=vec3(0.,0.,-1.);
  float ior=dielectricIOR();
  float frontF=fresnelExact(dot(normal,-incident),1./ior);
  vec3 internal=snellDirection(incident,normal,1./ior);
  float rearRatio=clamp(uOpticalShape.w,.04,.55);
  float travel=cap.x*(1.+rearRatio)/max(.18,-internal.z);
  vec2 rearXY=entry+internal.xy*travel;
  // Two fixed-point corrections place the exit on the shallow rear cap.
  // These are bounded independent of control count and animation amplitude.
  for(int refine=0;refine<2;refine++){
    vec4 rearCap=nativeCap(rearXY,radius,height,shoulder);
    travel=max(0.,front.z-dot(rearXY,slope)+rearRatio*rearCap.x)/max(.18,-internal.z);
    rearXY=entry+internal.xy*travel;
  }
  vec4 rearCap=nativeCap(rearXY,radius,height,shoulder);
  vec3 rearNormal=normalize(vec3(slope-rearRatio*rearCap.yz,-1.));
  float rearF=fresnelExact(clamp(dot(internal,rearNormal),0.,1.),ior);
  vec3 outgoing=snellDirection(internal,-rearNormal,ior);
  // Spatially varying lenses do not have an exact slab series. Summing the
  // local interface energies avoids artificial loss from a bounce-count cap.
  float denominator=max(.0001,1.-frontF*rearF);
  float transmit=(1.-rearF)/denominator;
  float returning=rearF*(1.-frontF)/denominator;
  vec2 center=uRect.xy+uRect.zw*.5-uViewport*.5;
  float worldScale=max(uViewport.x,uViewport.y);
  vec3 origin=vec3(center+entry,front.z)/worldScale;
  gEnvironmentDerivatives=0.;
  vec3 frontLight=environmentReflection(origin,reflect(incident,normal),roughness,footprint);
  vec3 reflected=reflect(internal,rearNormal);
  vec3 returnDirection=snellDirection(reflected,-normal,ior);
  vec3 rearLight=environmentReflection(origin,returnDirection,roughness,footprint);
  float gap=clamp(height*.38,1.,4.5);
  vec2 displacement=rearXY+outgoing.xy*(gap/max(.18,-outgoing.z))-entry;
  // UI lenses have a bounded projection footprint. This continuous bound
  // prevents near-horizontal rays from fetching an unrelated panel rim.
  float limit=min(24.,gClosedGeometry.smallSide*.42);
  displacement*=limit/sqrt(limit*limit+dot(displacement,displacement));
  vec2 screen=uRect.xy+uRect.zw*.5+entry+displacement;
  vec2 spectral=displacement*(.008*uDispersion);
  vec3 source=nativeSource(screen,spectral,roughness);
  source=mix(rearLight,source,smoothstep(.035,.20,-outgoing.z));
  vec3 attenuation=exp(-dielectricAbsorption(height,0.)*max(.01,travel)-vec3(.13,.065,.015)*clamp(uActive,0.,1.));
  return frontF*frontLight+(1.-frontF)*attenuation*(transmit*source+returning*rearLight);
}

vec4 shadeNativeGlass(){
  if(uDepth<.0001||uRefraction<.0001)return vec4(0.);
  if(uVeilPass>.5&&uVeilStrength<.0001)return vec4(0.);
  vec2 halfSize=uRect.zw*.5;
  float smallSide=min(uRect.z,uRect.w);
  float radius=clamp(uRadius,0.,smallSide*.5);
  prepareClosedGeometry(radius);
  float selection=clamp(uActive,0.,1.);
  float height=clamp(smallSide*uOpticalShape.x,.3,18.)*uDepth*(1.+.12*selection);
  float shoulder=clamp(smallSide*uOpticalShape.y,2.4,32.);
  shoulder=min(shoulder,max(2.4,smallSide*.5));
  if(uVeilPass>.5)height*=.55*clamp(uVeilStrength,0.,2.);
  vec4 face=faceField(vLocal,radius);
  float sd=face.w;
  if(sd>8.)return vec4(0.);
  vec2 normal=normalize(face.yz+vec2(.0000001));
  vec2 pixel=vec2(1.);
  #if LG_DERIVATIVES
    pixel=max(vec2(.125),fwidth(vLocal));
  #endif
  float aa=max(.12,dot(abs(normal),pixel)*.58);
  float coverage=1.-smoothstep(-aa,aa,sd);
  float softMaterial=step(.5,uMaterial)*(1.-step(1.5,uMaterial));
  float roughness=clamp(uRoughness*.72+softMaterial*.22+uSurfaceFinish.y+.06*selection,0.,.82);
  float footprint=clamp(1.25/max(5.,shoulder),.035,.22);
  vec3 linear=vec3(0.);
  if(coverage>.00001){
    // Sampling a covered centroid keeps a partly covered pixel's normal on
    // the real shoulder. Four samples are reserved for the high-quality rim.
    vec2 entry=vLocal-normal*max(0.,sd+aa*.36);
    if(uRenderQuality>.5&&sd>-1.5*max(pixel.x,pixel.y)){
      float weight=0.;
      for(int sampleIndex=0;sampleIndex<4;sampleIndex++){
        vec2 offset=vec2((sampleIndex==0||sampleIndex==2)?-.25:.25,
                         sampleIndex<2?-.25:.25)*pixel;
        vec2 point=vLocal+offset;
        float sampleSD=faceField(point,radius).w;
        float w=1.-smoothstep(-aa*.55,aa*.55,sampleSD);
        if(w>.001){
          point-=normal*max(0.,sampleSD+aa*.16);
          linear+=w*nativeOpticalSample(point,radius,height,shoulder,roughness,footprint);
          weight+=w;
        }
      }
      linear=weight>.0001?linear/weight:nativeOpticalSample(entry,radius,height,shoulder,roughness,footprint);
    }else linear=nativeOpticalSample(entry,radius,height,shoulder,roughness,footprint);
  }
  vec3 body=pow(max(linear,vec3(0.)),vec3(1./2.2));
  // A small height-dependent contact shadow separates a raised control from
  // its receiving panel. It occupies only uncovered pixels, never the face.
  float shadowSD=roundedBox(vLocal-vec2(height*.025,height*.16),halfSize,radius);
  float shadow=exp(-max(0.,shadowSD)/(1.+height*.12))*.095*(1.-coverage);
  vec3 shadowColor=mix(vec3(.14,.17,.20),vec3(.018,.025,.035),uDark);
  float alpha=coverage+shadow;
  return vec4((clamp(body,0.,1.)*coverage+shadowColor*shadow)*uOpacity,alpha*uOpacity);
}
