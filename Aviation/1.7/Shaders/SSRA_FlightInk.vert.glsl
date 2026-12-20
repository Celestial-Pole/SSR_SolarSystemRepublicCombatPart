#version 450
layout(location=0) in vec3 position; // @vertex Position required
layout(set=2,binding=0,std140) uniform MaterialUniforms { vec4 _ViewCrop; } m;
void main()
{
    vec2 p = position.xz * 2.;
    if (m._ViewCrop.z > 0.) p = m._ViewCrop.xy + p * m._ViewCrop.zw;
    gl_Position = vec4(p,0.,1.);
}
