#version 330

// El texto de Minecraft 1.21.11, mas el cielo de Apagaestrellas. Una letra del mundo con el rojo en 167 y el verde desde 224 no se
// dibuja como letra: tapa la pantalla entera, al fondo de todo, y el otro shader pinta ahi el cielo. Lo cuelga mundo/Cielo.java.

#moj_import <minecraft:fog.glsl>
#moj_import <minecraft:dynamictransforms.glsl>
#moj_import <minecraft:projection.glsl>
#moj_import <minecraft:globals.glsl>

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
// Lo que es igual en toda la pantalla se calcula aqui, una vez por esquina: ver que es cada uno en el otro shader.
flat out vec4 estadoCielo;
flat out vec2 giroCielo;
flat out vec4 fugazSale;
flat out vec3 fugazHacia;
flat out vec4 techoCielo;

// Hay cinco letras del cielo repartidas por la arena, para que con pocos chunks siempre haya una cargada: solo pinta la mas cercana.
const vec2 SITIOS[5] = vec2[5](vec2(0.0), vec2(28.0, 0.0), vec2(-28.0, 0.0), vec2(0.0, 28.0), vec2(0.0, -28.0));
// A que altura va el techo, desde la letra, y hasta donde llega.
const float ALTO = 100.0;
const float LEJOS = 3000.0;
const vec2 ESQUINAS[4] = vec2[4](vec2(-1.0, 1.0), vec2(-1.0, -1.0), vec2(1.0, -1.0), vec2(1.0, 1.0));

// Los estados del cielo, en el orden de Cielo.Estado: el color que lo tine y si hay estrellas.
const vec4 ESTADOS[4] = vec4[4](vec4(1.0, 1.0, 1.0, 1.0), vec4(1.0, 1.0, 1.0, 0.0), vec4(0.33, 0.31, 0.48, 0.0), vec4(1.0, 0.48, 0.36, 0.0));

const float TAU = 6.28318531;

vec3 azar(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.xxy + p.yxx) * p.zyx);
}

// Una fugaz por turno de 4 s, que sale en el primer segundo del turno: pasan de 3 a 5 s entre una y otra.
void fugaz(float tiempo) {
    float turno = floor(tiempo / 4.0);
    vec3 h = azar(vec3(turno, 71.0, 5.0));
    vec3 g = azar(vec3(turno, 72.0, 9.0));
    float va = (tiempo - turno * 4.0 - h.x) / (0.7 + 0.5 * g.x);
    if (va <= 0.0 || va >= 1.0) return;
    float rumbo = TAU * h.y;
    float alto = 0.45 + 0.65 * h.z;
    vec3 sale = vec3(cos(rumbo) * cos(alto), sin(alto), sin(rumbo) * cos(alto));
    vec3 hacia = normalize(vec3(-sin(rumbo), 0.0, cos(rumbo)) * (g.y < 0.5 ? -1.0 : 1.0) - vec3(0.0, 0.25 + 0.5 * g.z, 0.0));
    fugazSale = vec4(sale, va);
    fugazHacia = normalize(hacia - sale * dot(hacia, sale));
}

void main() {
    gl_Position = ProjMat * ModelViewMat * vec4(Position, 1.0);
    sphericalVertexDistance = fog_spherical_distance(Position);
    cylindricalVertexDistance = fog_cylindrical_distance(Position);
    vertexColor = Color * texelFetch(Sampler2, UV2 / 16, 0);
    texCoord0 = UV0;
    miraCielo = vec3(0.0, 1.0, 0.0);
    claseCielo = 0;
    estadoCielo = vec4(1.0);
    giroCielo = vec2(1.0, 0.0);
    fugazSale = vec4(0.0);
    fugazHacia = vec3(0.0);
    techoCielo = vec4(0.0);

    ivec3 marca = ivec3(round(Color.rgb * 255.0));
    // La interfaz no tiene perspectiva: ahi nunca hay cielo.
    if (marca.r != 167 || marca.g < 208 || ProjMat[3][3] > 0.5) return;
    if (marca.g < 224) {
        claseCielo = 2;
        vertexColor = vec4(1.0, 1.0, 1.0, Color.a);
        return;
    }
    claseCielo = 1;
    // El azul de la letra dice de que estado viene, a cual va y cuanto lleva.
    estadoCielo = mix(ESTADOS[marca.b >> 6], ESTADOS[(marca.b >> 4) & 3], float(marca.b & 15) / 15.0);
    float tiempo = GameTime * 1200.0;
    giroCielo = vec2(cos(TAU * tiempo / 1200.0), sin(TAU * tiempo / 1200.0));
    fugaz(tiempo);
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
    mat4 camara = ProjMat * ModelViewMat;
    mat4 alReves = inverse(camara);
    vec4 lejos = alReves * vec4(esquina, 0.5, 1.0);
    vec4 cerca = alReves * vec4(esquina, -0.5, 1.0);
    miraCielo = lejos.xyz / lejos.w - cerca.xyz / cerca.w;
    // El techo solo llega hasta donde se corta la vista, que depende de los chunks de cada uno. Se cuenta un 10% menos, de margen:
    // donde haya duda pintan los dos y no queda ningun hueco.
    float corte = 1.0 / (alReves * vec4(0.0, 0.0, 1.0, 1.0)).w;
    if (corte > 1.0) techoCielo = vec4(Position.y + ALTO, vec3(camara[0].w, camara[1].w, camara[2].w) / (corte * 0.9));
}
