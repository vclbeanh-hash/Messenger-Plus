// LEM offline generic voice effects using WORLD (modified BSD).
#include <algorithm>
#include <cmath>
#include <vector>
#include "world/dio.h"
#include "world/stonemask.h"
#include "world/cheaptrick.h"
#include "world/d4c.h"
#include "world/synthesis.h"

extern "C" int lem_world_voice(const float *input, float *output, int count, int rate,
                              double pitch, double formant) {
  if (!input || !output || rate < 16000 || rate > 48000 ||
      count < rate/4 || count > 15*rate || pitch < 1 || pitch > 1.65 ||
      formant < 1 || formant > 1.25) return 0;
  try {
    constexpr double period = 5.0;
    std::vector<double> x(count);
    double energy = 0;
    for (int i=0;i<count;i++) {
      x[i] = std::isfinite(input[i]) ? std::clamp((double)input[i],-1.0,1.0) : 0;
      energy += x[i]*x[i];
    }
    if (energy/count < 1e-9) return 0;
    DioOption d; InitializeDioOption(&d);
    d.frame_period=period; d.f0_floor=65; d.f0_ceil=600;
    int frames=GetSamplesForDIO(rate,count,period);
    if(frames<2 || frames>3100) return 0;
    std::vector<double> times(frames), raw(frames), f0(frames);
    Dio(x.data(),count,rate,&d,times.data(),raw.data());
    StoneMask(x.data(),count,rate,times.data(),raw.data(),frames,f0.data());
    CheapTrickOption ct; InitializeCheapTrickOption(rate,&ct);
    int fft=GetFFTSizeForCheapTrick(rate,&ct);
    int bins=fft/2+1;
    if(fft<256||fft>8192) return 0;
    std::vector<double> spec((size_t)frames*bins), ap((size_t)frames*bins);
    std::vector<double*> sp(frames),a(frames);
    for(int i=0;i<frames;i++){sp[i]=spec.data()+(size_t)i*bins;a[i]=ap.data()+(size_t)i*bins;}
    CheapTrick(x.data(),count,rate,times.data(),f0.data(),frames,&ct,sp.data());
    D4COption dc; InitializeD4COption(&dc);
    D4C(x.data(),count,rate,times.data(),f0.data(),frames,fft,&dc,a.data());
    std::vector<double> tmp(bins);
    int voiced=0;
    for(int i=0;i<frames;i++){
      if(f0[i]>0){f0[i]=std::min(650.0,f0[i]*pitch);voiced++;}
      // Shift spectral-envelope resonances rather than resampling speech.
      std::copy(sp[i],sp[i]+bins,tmp.begin());
      for(int k=0;k<bins;k++){
        double pos=k/formant;
        int lo=std::min(bins-1,(int)pos),hi=std::min(bins-1,lo+1);
        double frac=pos-lo;
        sp[i][k]=std::max(1e-12, tmp[lo]*(1-frac)+tmp[hi]*frac);
      }
    }
    if(voiced<3)return 0;
    std::vector<double> y(count);
    Synthesis(f0.data(),frames,sp.data(),a.data(),fft,period,rate,count,y.data());
    double peak=0;
    for(double v:y){if(!std::isfinite(v))return 0;peak=std::max(peak,std::abs(v));}
    if(peak<1e-6)return 0;
    double gain=std::min(1.0,0.95/peak);
    for(int i=0;i<count;i++)output[i]=(float)(y[i]*gain);
    return 1;
  } catch (...) {return 0;}
}
#ifdef LEM_WORLD_TEST
int main() {
  const int rate=16000,n=rate*2;
  std::vector<float> x(n),y(n);
  for(int i=0;i<n;i++) {
    double t=(double)i/rate;
    x[i]=(float)(0.18*std::sin(2*3.141592653589793*140*t)+0.08*std::sin(2*3.141592653589793*280*t)+0.04*std::sin(2*3.141592653589793*420*t));
  }
  return lem_world_voice(x.data(),y.data(),n,rate,1.35,1.12)?0:1;
}
#endif
