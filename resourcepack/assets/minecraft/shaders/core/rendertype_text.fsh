#version 330

// El texto de Minecraft 1.21.11, mas el cielo de Apagaestrellas: ver rendertype_text.vsh.

#moj_import <minecraft:fog.glsl>
#moj_import <minecraft:dynamictransforms.glsl>
#moj_import <minecraft:globals.glsl>

uniform sampler2D Sampler0;

in float sphericalVertexDistance;
in float cylindricalVertexDistance;
in vec4 vertexColor;
in vec2 texCoord0;
in vec3 miraCielo;
flat in int claseCielo;
flat in int estadoCielo;

out vec4 fragColor;

// Cielo de la Apagaestrellas. Todo calculado: sin texturas ni uniforms propios.
//
//   vec3 cieloApagaestrellas(vec3 direccion, float tiempo)
//
// direccion: hacia donde mira el pixel, en ejes del mundo (+Y arriba, +Z sur). No hace falta normalizarla.
//            Sin la posicion de la camara: asi el cielo queda en el infinito.
// tiempo:    segundos. Todo se repite exacto cada 1200 s, lo que tarda GameTime en dar la vuelta:
//            con GameTime de Minecraft, tiempo = GameTime * 1200.0, sin saltos.
// Devuelve el color final, de 0 a 1, listo para fragColor. Pide GLSL 330 y va solo en el fragment shader:
// usa fwidth, asi que conviene llamarla fuera de un if.

// De 0 a 1: apaga las estrellas y las fugaces. La pone quien llama, antes de llamar.
float cieloEstrellas = 1.0;

const float CIELO_TAU = 6.28318531;
// Centro del agujero negro (sur, a 38 grados de altura) y radio de su sombra, en radianes.
const vec3 CIELO_AGUJERO = vec3(0.0, 0.61588, 0.78784);
const float CIELO_RADIO = 0.075;

uvec3 cieloMezcla(uvec3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    return v;
}

vec3 cieloAzar(ivec3 p) {
    return vec3(cieloMezcla(uvec3(p + 4096)) >> 8u) / 16777216.0;
}

float cieloPunto(vec3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.zyx + 31.32);
    return fract((p.x + p.y) * p.z);
}

float cieloRuido(vec3 p) {
    vec3 i = floor(p), f = p - i;
    f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    vec2 e = vec2(0.0, 1.0);
    return mix(
        mix(mix(cieloPunto(i), cieloPunto(i + e.yxx), f.x),
            mix(cieloPunto(i + e.xyx), cieloPunto(i + e.yyx), f.x), f.y),
        mix(mix(cieloPunto(i + e.xxy), cieloPunto(i + e.yxy), f.x),
            mix(cieloPunto(i + e.xyy), cieloPunto(i + e.yyy), f.x), f.y), f.z);
}

// Cada octava va girada, para que no se vea la cuadricula.
const mat3 CIELO_GIRO = mat3(0.00, 1.60, 1.20, -1.60, 0.72, -0.96, -1.20, -0.96, 1.28);

float cieloNube(vec3 p) {
    float s = 0.5 * cieloRuido(p);
    p = CIELO_GIRO * p; s += 0.25 * cieloRuido(p);
    p = CIELO_GIRO * p; s += 0.125 * cieloRuido(p);
    p = CIELO_GIRO * p; s += 0.0625 * cieloRuido(p);
    return s / 0.9375;
}

// Una estrella como mucho por celda, siempre lejos del borde: no hay que mirar las celdas vecinas.
vec3 cieloCapa(vec3 d, float celdas, float cuantas, float radio, float pixel, float tiempo) {
    vec3 a = abs(d);
    int eje = a.x > a.y && a.x > a.z ? 0 : (a.y > a.z ? 1 : 2);
    vec3 q = eje == 0 ? d.yzx : (eje == 1 ? d.zxy : d);
    float lado = q.z < 0.0 ? -1.0 : 1.0;
    vec2 celda = floor((q.xy / abs(q.z) * 0.5 + 0.5) * celdas);
    ivec3 id = ivec3(ivec2(celda), eje * 2 + (lado > 0.0 ? 1 : 0) + int(celdas) * 8);
    vec3 h = cieloAzar(id);
    vec3 g = cieloAzar(id + ivec3(977, 331, 0));
    if (g.x > cuantas) return vec3(0.0);

    vec2 c = (celda + 0.2 + 0.6 * h.xy) / celdas * 2.0 - 1.0;
    vec3 e = normalize(vec3(c, lado));
    e = eje == 0 ? e.zxy : (eje == 1 ? e.yzx : e);

    float brillo = 0.25 + 0.75 * h.z * h.z * h.z;
    float r = radio * (0.6 + 0.4 * h.z);
    // Nunca mas chica que un pixel (parpadearia al girar la camara): se apaga en vez de achicarse.
    float visto = max(r, pixel * 0.9);
    brillo *= mix(1.0, r / visto, 0.6);
    float dist = length(d - e);
    float luz = 1.0 - smoothstep(visto * 0.25, visto, dist);
    luz += 0.12 * exp(-dist * dist / (visto * visto * 7.0));

    float vueltas = floor(120.0 + 480.0 * g.y);
    float titila = 0.78 + 0.22 * sin(CIELO_TAU * (vueltas * tiempo / 1200.0 + g.z));
    vec3 color = g.z < 0.6 ? mix(vec3(0.72, 0.80, 1.0), vec3(1.0), g.z / 0.6)
                           : mix(vec3(1.0, 0.95, 0.88), vec3(1.0, 0.72, 0.86), (g.z - 0.6) / 0.4);
    return color * (luz * brillo * titila);
}

// Una fugaz por turno de 4 s, que sale en el primer segundo del turno: pasan de 3 a 5 s entre una y otra.
vec3 cieloFugaz(vec3 d, float pixel, float tiempo) {
    float turno = floor(tiempo / 4.0);
    vec3 h = cieloAzar(ivec3(int(turno), 71, 5));
    vec3 g = cieloAzar(ivec3(int(turno), 72, 9));
    float va = (tiempo - turno * 4.0 - h.x) / (0.7 + 0.5 * g.x);
    if (va <= 0.0 || va >= 1.0) return vec3(0.0);
    float rumbo = CIELO_TAU * h.y;
    float alto = 0.45 + 0.65 * h.z;
    vec3 sale = vec3(cos(rumbo) * cos(alto), sin(alto), sin(rumbo) * cos(alto));
    vec3 costado = vec3(-sin(rumbo), 0.0, cos(rumbo)) * (g.y < 0.5 ? -1.0 : 1.0);
    vec3 hacia = normalize(costado - vec3(0.0, 0.25 + 0.5 * g.z, 0.0));
    hacia = normalize(hacia - sale * dot(hacia, sale));
    if (dot(d, sale) < 0.6) return vec3(0.0);
    // A lo largo del recorrido (x) y hacia el costado (y).
    float x = dot(d, hacia) - va * 0.42;
    float y = abs(dot(d, cross(sale, hacia)));
    float cola = 0.16 * smoothstep(0.0, 0.3, va);
    float largo = clamp(1.0 + x / max(cola, 0.001), 0.0, 1.0) * (1.0 - smoothstep(0.0, 0.003, x));
    float ancho = max(0.0016 * largo, pixel * 0.8);
    float luz = largo * largo * exp(-y * y / (ancho * ancho));
    luz += 0.8 * exp(-(x * x + y * y) / 0.000012);
    return vec3(0.85, 0.90, 1.0) * luz * 1.6 * smoothstep(0.0, 0.1, va) * (1.0 - smoothstep(0.65, 1.0, va));
}

vec3 cieloNebulosa(vec3 d, float tiempo, out float banda) {
    float n1 = cieloNube(d * 2.6 + 7.3);
    float n2 = cieloNube(d * 5.5 + vec3(3.1, 17.7, 9.2) + n1 * 1.6);
    // La franja: un circulo entero alrededor, torcido por las nubes.
    float h = dot(d, vec3(0.5145, 0.6860, -0.5145)) + (n1 - 0.5) * 0.42;
    banda = exp(-h * h * 26.0);
    float nucleo = exp(-h * h * 150.0);
    float respira = 0.94 + 0.06 * sin(CIELO_TAU * tiempo / 24.0);

    vec3 c = mix(vec3(0.030, 0.020, 0.085), vec3(0.075, 0.035, 0.165), smoothstep(0.25, 0.75, n1));
    c += vec3(0.055, 0.075, 0.250) * smoothstep(0.42, 0.78, n2) * 0.8;
    c += vec3(0.030, 0.260, 0.310) * smoothstep(0.50, 0.80, 1.0 - n1) * smoothstep(0.35, 0.75, n2);
    c += vec3(0.330, 0.130, 0.560) * banda * (0.20 + 0.95 * n2 * n2) * respira;
    c += vec3(0.800, 0.400, 0.620) * nucleo * smoothstep(0.30, 0.80, n2) * 0.85 * respira;
    // Polvo oscuro por el medio de la franja.
    float polvo = exp(-pow((h + (n2 - 0.5) * 0.16) * 24.0, 2.0)) * smoothstep(0.35, 0.60, n1 + 0.10);
    return c * (1.0 - 0.72 * polvo);
}

// p: posicion en radios de la sombra. rgb = luz del disco, a = cuanto tapa lo de detras.
vec4 cieloDisco(float r, vec2 plano, float dentro, float fuera, float tiempo) {
    float forma = smoothstep(dentro, dentro + 0.25, r) * (1.0 - smoothstep(fuera * 0.55, fuera, r));
    if (forma <= 0.0) return vec4(0.0);
    // El gas de dentro gira mas rapido. Dos capas que se relevan cada 10 s: nunca se enrosca del todo.
    float gas = 0.0;
    for (int i = 0; i < 2; i++) {
        float fase = fract(tiempo / 10.0 + 0.5 * float(i));
        float giro = -(fase - 0.5) * 9.0 / (r * sqrt(r));
        float cs = cos(giro), sn = sin(giro);
        vec2 u = mat2(cs, sn, -sn, cs) * plano / r;
        gas += (1.0 - abs(2.0 * fase - 1.0)) * cieloRuido(vec3(u * 2.2, r * 5.0 + 11.0 * float(i)));
    }
    float calor = clamp(1.0 - (r - dentro) / (fuera - dentro), 0.0, 1.0);
    float luz = forma * (0.25 + 1.35 * gas * gas) * (0.35 + 1.5 * calor * calor);
    vec3 color = mix(vec3(0.85, 0.20, 0.16), vec3(1.0, 0.50, 0.16), smoothstep(0.05, 0.45, calor));
    color = mix(color, vec3(1.0, 0.90, 0.70), smoothstep(0.45, 1.0, calor));
    return vec4(color * luz, clamp(forma * (0.35 + gas), 0.0, 1.0));
}

vec3 cieloApagaestrellas(vec3 direccion, float tiempo) {
    vec3 d = normalize(direccion);
    vec3 paso = fwidth(d);
    float pixel = clamp(length(paso) * 0.75, 0.0003, 0.004);

    // El agujero negro dobla la luz de lo que tiene detras.
    float cerca = dot(d, CIELO_AGUJERO);
    float r = 100.0;
    vec3 lejos = d;
    if (cerca > 0.7) {
        vec3 lado = d - CIELO_AGUJERO * cerca;
        r = length(lado) / CIELO_RADIO;
        float dobla = 2.4 / max(r * r, 0.5) * (1.0 - smoothstep(4.0, 8.0, r));
        lejos = normalize(d - lado * dobla);
    }

    // Toda la boveda da una vuelta cada 20 minutos.
    float giro = CIELO_TAU * tiempo / 1200.0;
    float cs = cos(giro), sn = sin(giro);
    vec3 b = vec3(cs * lejos.x + sn * lejos.z, lejos.y, cs * lejos.z - sn * lejos.x);

    float banda;
    vec3 c = cieloNebulosa(b, tiempo, banda);
    if (cieloEstrellas > 0.0) {
        vec3 puntos = cieloCapa(b, 110.0, 0.30 + 0.45 * banda, 0.0011, pixel, tiempo) * 0.75;
        puntos += cieloCapa(b, 47.0, 0.45, 0.0016, pixel, tiempo);
        puntos += cieloCapa(b, 13.0, 0.40, 0.0027, pixel, tiempo) * 1.5;
        puntos += cieloFugaz(d, pixel, tiempo);
        c += puntos * cieloEstrellas;
    }

    if (r < 7.0) {
        // Ejes del dibujo, con el disco un poco ladeado.
        vec3 ejeX = vec3(-1.0, 0.0, 0.0);
        vec3 ejeY = cross(CIELO_AGUJERO, ejeX);
        ejeY *= sign(ejeY.y);
        vec2 p = vec2(dot(d, ejeX), dot(d, ejeY)) / CIELO_RADIO;
        p = vec2(0.970 * p.x - 0.242 * p.y, 0.242 * p.x + 0.970 * p.y);
        float borde = pixel / CIELO_RADIO;

        c += vec3(0.62, 0.20, 0.22) * 0.55 * exp(-max(r - 1.0, 0.0) * 1.5) * (1.0 - smoothstep(4.0, 7.0, r));
        // La parte de atras del disco, que la gravedad levanta por encima y por debajo de la sombra.
        float arriba = smoothstep(-0.6, 0.8, p.y);
        vec4 arco = cieloDisco(r, p, 1.02, mix(1.45, 2.15, arriba), tiempo);
        c = mix(c, arco.rgb, arco.a * 0.8) + arco.rgb * 0.35;
        // La sombra y su anillo de luz.
        c *= smoothstep(1.0 - borde, 1.0 + borde, r);
        float ancho = max(0.030, borde);
        c += vec3(1.0, 0.86, 0.62) * exp(-pow((r - 1.045) / ancho, 2.0));
        // El disco visto casi de canto: por delante de la sombra, y por detras tapado por ella.
        vec2 plano = vec2(p.x, p.y / 0.16);
        float rd = length(plano);
        float delante = p.y < 0.0 ? 1.0 : smoothstep(1.0 - borde, 1.0 + borde, r);
        vec4 disco = cieloDisco(rd, plano, 1.25, 4.3, tiempo) * delante;
        // El lado que viene hacia nosotros brilla mas.
        disco.rgb *= 1.0 - 0.13 * p.x;
        c = mix(c, disco.rgb, disco.a) + disco.rgb * 0.45;
    }

    // Suaviza los blancos y rompe las franjas de los degradados.
    c = 1.0 - exp(-c * 1.35);
    c += (cieloPunto(vec3(gl_FragCoord.xy, 1.0)) - 0.5) / 255.0;
    return clamp(c, 0.0, 1.0);
}

// Los estados del cielo, en el orden de Cielo.Estado: el color que lo tine y si hay estrellas.
const vec4 ESTADOS[4] = vec4[4](vec4(1.0, 1.0, 1.0, 1.0), vec4(1.0, 1.0, 1.0, 0.0), vec4(0.33, 0.31, 0.48, 0.0), vec4(1.0, 0.48, 0.36, 0.0));

void main() {
    if (claseCielo == 1) {
        // El azul de la letra dice de que estado viene, a cual va y cuanto lleva.
        vec4 estado = mix(ESTADOS[estadoCielo >> 6], ESTADOS[(estadoCielo >> 4) & 3], float(estadoCielo & 15) / 15.0);
        cieloEstrellas = estado.a;
        fragColor = vec4(cieloApagaestrellas(normalize(miraCielo), GameTime * 1200.0) * estado.rgb, 1.0);
        return;
    }
    vec4 color = texture(Sampler0, texCoord0) * vertexColor * ColorModulator;
    if (color.a < 0.1) discard;
    if (claseCielo == 2) {
        fragColor = color;
        return;
    }
    fragColor = apply_fog(color, sphericalVertexDistance, cylindricalVertexDistance, FogEnvironmentalStart, FogEnvironmentalEnd, FogRenderDistanceStart, FogRenderDistanceEnd, FogColor);
}
