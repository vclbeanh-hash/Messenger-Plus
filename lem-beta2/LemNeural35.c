/* Beta 35 experimental local-only TTS bridge.
 * Only the three bundled, published VieNeu presets are accepted.
 * Caller must obtain/review local transcription before synthesis.
 * No reference-audio or remote service API, no automatic send.
 */
#include "audiocpp.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

typedef struct { float *mono; size_t frames; int sample_rate; } lem_neural_audio;
void lem_neural_free(lem_neural_audio *a) {
    if (a) { free(a->mono); memset(a,0,sizeof(*a)); }
}
static void quiet_log(audiocpp_log_level level,const char *text,void *ctx) {
    (void)level; (void)text; (void)ctx;
}
static int regular_readable(const char *path) {
    FILE *f=fopen(path,"rb"); if(!f)return 0; fclose(f);return 1;
}
/* Return only numeric stage codes; do not log transcript or file paths.
 * Run serially in a background queue. root contains official GGUF,
 * voices/{truc_ly,ngoc_tran,my_duyen}/ and the SEA-G2P dictionary.
 */
int lem_neural_synthesize(const char *root,const char *g2p_library,
                          int region,const char *reviewed_text,
                          lem_neural_audio *out) {
    if(!out)return 1; memset(out,0,sizeof(*out));
    if(!root||!g2p_library||!reviewed_text||region<0||region>2||
       !*reviewed_text||strlen(reviewed_text)>1200)return 1;
    const char *ids[]={"truc_ly","ngoc_tran","my_duyen"};
    char model_path[4096],codes[4096],emb[4096],dict[4096],text[1320];
    if(snprintf(model_path,sizeof model_path,"%s/vieneu-v3-turbo-q8_0.gguf",root)>=(int)sizeof model_path||
       snprintf(codes,sizeof codes,"%s/voices/%s/ref_codes.txt",root,ids[region])>=(int)sizeof codes||
       snprintf(emb,sizeof emb,"%s/voices/%s/speaker.emb.txt",root,ids[region])>=(int)sizeof emb||
       snprintf(dict,sizeof dict,"%s/sea_g2p.bin",root)>=(int)sizeof dict||
       snprintf(text,sizeof text,"Đây là giọng nói tổng hợp. %s",reviewed_text)>=(int)sizeof text)return 1;
    if(!regular_readable(model_path)||!regular_readable(codes)||!regular_readable(emb)||
       !regular_readable(dict)||!regular_readable(g2p_library))return 2;
    if((audiocpp_abi_version()>>16)!=AUDIOCPP_ABI_VERSION_MAJOR)return 3;
    audiocpp_registry *reg=NULL; audiocpp_model *model=NULL;
    audiocpp_session *session=NULL; audiocpp_request *req=NULL;
    audiocpp_result *res=NULL; audiocpp_options *opts=NULL;
    int rc=4;
    const float *samples=NULL; size_t frames=0; int rate=0,channels=0;
    audiocpp_model_config cfg={"vieneu_v3_turbo",NULL,NULL,NULL};
    audiocpp_backend_config backend={"cpu",0,2};
    audiocpp_log_set(quiet_log,NULL);
    if(audiocpp_registry_create(NULL,&reg)!=AUDIOCPP_OK)goto end;
    rc=5;
    if(audiocpp_model_load(reg,model_path,&cfg,NULL,&model)!=AUDIOCPP_OK)goto end;
    rc=6;
    opts=audiocpp_options_create();
    if(!opts||audiocpp_options_set(opts,"vieneu_v3_turbo.g2p_dict_file",dict)!=AUDIOCPP_OK||
       audiocpp_options_set(opts,"vieneu_v3_turbo.g2p_library",g2p_library)!=AUDIOCPP_OK||
       audiocpp_session_create(model,"tts","offline",&backend,opts,&session)!=AUDIOCPP_OK)goto end;
    rc=7;
    req=audiocpp_request_create();
    if(!req||audiocpp_request_set_text(req,text,NULL)!=AUDIOCPP_OK||
       audiocpp_request_set_option(req,"reference_codes_file",codes)!=AUDIOCPP_OK||
       audiocpp_request_set_option(req,"speaker_embedding_file",emb)!=AUDIOCPP_OK)goto end;
    rc=8;
    if(audiocpp_session_run(session,req,&res)!=AUDIOCPP_OK)goto end;
    rc=9;
    if(audiocpp_result_audio(res,&samples,&frames,&rate,&channels)!=AUDIOCPP_OK||
       !samples||rate!=48000||(channels!=1&&channels!=2)||frames<4800||frames>48000*60)goto end;
    out->mono=malloc(frames*sizeof(float)); if(!out->mono)goto end;
    double power=0;
    for(size_t i=0;i<frames;i++){
        float v=0; for(int c=0;c<channels;c++)v+=samples[i*channels+c]/channels;
        if(!isfinite(v))goto end;
        v=fmaxf(-1,fminf(1,v));out->mono[i]=v;power+=v*v;
    }
    if(power/frames<1e-8)goto end;
    out->frames=frames;out->sample_rate=rate;rc=0;
end:
    if(rc)lem_neural_free(out);
    audiocpp_result_free(res);audiocpp_request_free(req);
    audiocpp_session_free(session);audiocpp_options_free(opts);
    audiocpp_model_free(model);audiocpp_registry_free(reg);
    return rc;
}
