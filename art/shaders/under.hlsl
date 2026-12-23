#include "hud.h"

float4 main(float2 uv : TEXCOORD0) : COLOR { return dim(uv, -1); }
