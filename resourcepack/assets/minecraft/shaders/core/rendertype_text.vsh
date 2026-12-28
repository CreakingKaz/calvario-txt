#version 330

// El texto de Minecraft 1.21.11, mas el cielo de Apagaestrellas. Una letra del mundo con el rojo en 167 y el verde desde 224 no se
// dibuja como letra: tapa la pantalla entera, al fondo de todo, y el otro shader pinta ahi el cielo. Lo cuelga mundo/Cielo.java.

#moj_import <minecraft:fog.glsl>
#moj_import <minecraft:dynamictransforms.glsl>
#moj_import <minecraft:projection.glsl>

in vec3 Position;
in vec4 Color;
in vec2 UV0;
in ivec2 UV2;

uniform sampler2D Sampler2;

out float sphericalVertexDistance;
out float cylindricalVertexDistance;
out vec4 vertexColor;
out vec2 texCoord0;
// Hacia donde mira cada pixel, en ejes del mundo.
out vec3 miraCielo;
// 0 es texto normal, 1 el cielo y 2 una letra a la que no le llega la niebla.
flat out int claseCielo;
flat out int estadoCielo;

// Hay cinco letras del cielo repartidas por la arena, para que con pocos chunks siempre haya una cargada: solo pinta la mas cercana.
const vec2 SITIOS[5] = vec2[5](vec2(0.0), vec2(28.0, 0.0), vec2(-28.0, 0.0), vec2(0.0, 28.0), vec2(0.0, -28.0));
// A que altura va el techo, desde la letra, y hasta donde llega.
const float ALTO = 100.0;
const float LEJOS = 3000.0;
const vec2 ESQUINAS[4] = vec2[4](vec2(-1.0, 1.0), vec2(-1.0, -1.0), vec2(1.0, -1.0), vec2(1.0, 1.0));

void main() {
    gl_Position = ProjMat * ModelViewMat * vec4(Position, 1.0);
    sphericalVertexDistance = fog_spherical_distance(Position);
    cylindricalVertexDistance = fog_cylindrical_distance(Position);
    vertexColor = Color * texelFetch(Sampler2, UV2 / 16, 0);
    texCoord0 = UV0;
    miraCielo = vec3(0.0, 1.0, 0.0);
    claseCielo = 0;
    estadoCielo = 0;

    ivec3 marca = ivec3(round(Color.rgb * 255.0));
    // La interfaz no tiene perspectiva: ahi nunca hay cielo.
    if (marca.r != 167 || marca.g < 208 || ProjMat[3][3] > 0.5) return;
    if (marca.g < 224) {
        claseCielo = 2;
        vertexColor = vec4(1.0, 1.0, 1.0, Color.a);
        return;
    }
    claseCielo = 1;
    estadoCielo = marca.b;
    // Desde 232 es el techo: el mismo cielo, pero en un plano por debajo de las nubes de Minecraft, para taparlas.
    bool techo = marca.g >= 232;
    int cual = min(marca.g & 7, 4);
    vec2 centro = Position.xz - SITIOS[cual];
    for (int i = 0; i < 5; i++) {
        float suya = length(centro + SITIOS[i]);
        float mia = length(Position.xz);
        if (i != cual && (suya < mia - 0.05 || (suya < mia + 0.05 && i < cual))) {
            gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
            return;
        }
    }
    vec2 esquina = ESQUINAS[gl_VertexID % 4];
    if (techo) {
        miraCielo = vec3(esquina.x * LEJOS, Position.y + ALTO, esquina.y * LEJOS);
        gl_Position = ProjMat * ModelViewMat * vec4(miraCielo, 1.0);
        return;
    }
    gl_Position = vec4(esquina, 0.999999, 1.0);
    vec4 lejos = inverse(ProjMat * ModelViewMat) * vec4(esquina, 0.5, 1.0);
    vec4 cerca = inverse(ProjMat * ModelViewMat) * vec4(esquina, -0.5, 1.0);
    miraCielo = lejos.xyz / lejos.w - cerca.xyz / cerca.w;
}
