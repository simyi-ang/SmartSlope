#pragma once
// Define SMARTSLOPE_EI_HEADER to the exported Arduino library header in BoardConfig.h.
// Example: #define SMARTSLOPE_EI_HEADER "motion_inferencing.h"
// The impulse must accept one window with FOUR precomputed features in this order:
// acceleration RMS, jerk RMS, SW-420 event count, microphone RMS.
#ifdef SMARTSLOPE_EI_HEADER
#include SMARTSLOPE_EI_HEADER
#include <string.h>
static_assert(EI_CLASSIFIER_DSP_INPUT_FRAME_SIZE==4, "Export an impulse accepting four features");
inline float impulseScore(float f[4]){
 signal_t signal;
 if(numpy::signal_from_buffer(f,4,&signal)!=0)return NAN;
 ei_impulse_result_t result={};
 if(run_classifier(&signal,&result,false)!=EI_IMPULSE_OK)return NAN;
 for(size_t i=0;i<EI_CLASSIFIER_LABEL_COUNT;i++)
   if(strcmp(result.classification[i].label,"movement")==0)return result.classification[i].value;
 return NAN;
}
#endif
