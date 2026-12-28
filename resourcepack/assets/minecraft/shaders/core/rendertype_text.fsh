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
const float CIELO_RADIO = 0.098;
// Ejes del agujero en la pantalla, derecha y arriba, ya ladeados con el disco.
const vec3 CIELO_DERECHA = vec3(-0.9703, -0.1906, 0.1490);
const vec3 CIELO_ARRIBA = vec3(-0.2419, 0.7644, -0.5976);
// Hacia donde mira la cara de arriba del disco, en esos ejes: lo vemos casi de canto, 9 grados desde arriba.
const vec3 CIELO_CARA = vec3(0.0, 0.98769, -0.15643);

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

// Un punto del disco, en radios del agujero (r va de 2.6 a 11.5). rgb = luz, a = cuanto tapa lo de detras.
vec4 cieloDisco(vec3 punto, vec3 rayo, bool detalle, float pixel, float tiempo) {
    float r = length(punto);
    float forma = smoothstep(2.6, 3.3, r) * (1.0 - smoothstep(6.0, 11.5, r));
    if (forma <= 0.0) return vec4(0.0);
    vec3 fondo = cross(vec3(1.0, 0.0, 0.0), CIELO_CARA);
    vec2 u = vec2(punto.x, dot(punto, fondo)) / r;
    // El gas de dentro gira mas rapido. Dos capas que se relevan cada 10 s: nunca se enrosca del todo.
    float gas = 0.45;
    if (detalle) {
        // Cuanto disco entra en un pixel: donde se ve de canto los hilos finos se borran, para que no salgan dientes.
        float junto = pixel * (0.3 + abs(u.y) / max(abs(dot(rayo, CIELO_CARA)), 0.05));
        float grueso = 0.62 * (1.0 - smoothstep(0.25, 0.8, junto * 2.1));
        float fino = 0.38 * (1.0 - smoothstep(0.25, 0.8, junto * 6.0));
        gas = 0.0;
        for (int i = 0; i < 2; i++) {
            float fase = fract(tiempo / 10.0 + 0.5 * float(i));
            float giro = (fase - 0.5) * 34.0 / (r * sqrt(r));
            float cs = cos(giro), sn = sin(giro);
            vec2 w = mat2(cs, sn, -sn, cs) * u;
            float hilos = 0.5 + grueso * (cieloRuido(vec3(w * 1.7, r * 2.1 + 19.0 * float(i))) - 0.5)
                        + fino * (cieloRuido(vec3(w * 3.6, r * 6.0 + 41.0 * float(i))) - 0.5);
            gas += (1.0 - abs(2.0 * fase - 1.0)) * hilos;
        }
    }
    gas = smoothstep(0.22, 0.78, gas);
    float calor = clamp((11.5 - r) / 8.5, 0.0, 1.0);
    // El lado que viene hacia nosotros brilla mas y mas blanco; el que se va, menos y mas rojo.
    vec3 corre = normalize(cross(CIELO_CARA, punto)) * sqrt(0.5 / r);
    float g = 1.0 / (1.0 + 1.1 * dot(corre, rayo));
    float t = calor * g;
    vec3 color = mix(vec3(0.62, 0.10, 0.30), vec3(1.0, 0.36, 0.10), smoothstep(0.10, 0.50, t));
    color = mix(color, vec3(1.0, 0.80, 0.48), smoothstep(0.45, 0.95, t));
    color = mix(color, vec3(1.0, 0.96, 0.92), smoothstep(1.00, 1.50, t));
    float luz = forma * (0.05 + 1.25 * gas * gas) * (0.22 + 2.6 * calor * calor * calor) * g * g;
    return vec4(color * luz, forma * clamp(0.30 + 0.85 * gas, 0.0, 0.97));
}

// Sigue el rayo de luz mientras la gravedad lo dobla, y junta el disco cada vez que lo cruza: de ahi salen solos el
// arco de arriba, el de abajo y el anillo fino. p: posicion en la pantalla, en radios de la sombra.
// luz.rgb = lo que brilla, luz.a = cuanto se ve lo de detras, sale = hacia donde termina yendo el rayo.
void cieloGravedad(vec2 p, float pixel, float tiempo, out vec4 luz, out vec3 sale) {
    vec3 x = vec3(p * 2.598, -14.0);
    vec3 v = vec3(0.0, 0.0, 1.0);
    vec3 m = cross(x, v);
    float h2 = dot(m, m);
    float alto = dot(x, CIELO_CARA);
    int cruces = 0;
    float bruma = 0.0;
    luz = vec4(0.0, 0.0, 0.0, 1.0);
    for (int i = 0; i < 56; i++) {
        float r2 = dot(x, x);
        if (r2 < 1.0) {
            luz.a = 0.0;
            break;
        }
        if (r2 > 215.0 && x.z > 0.0) break;
        float r = sqrt(r2);
        float dt = clamp(0.16 * (r - 0.6), 0.07, 1.3);
        vec3 medio = x + v * dt * 0.5;
        float q = dot(medio, medio);
        v += medio * (-1.5 * h2 * dt / (q * q * sqrt(q)));
        vec3 y = medio + v * dt * 0.5;
        float altoY = dot(y, CIELO_CARA);
        bruma += luz.a * dt * exp(-abs(altoY) * 1.6) / (1.0 + 0.06 * r2 * r);
        if (alto * altoY < 0.0 && cruces < 3) {
            vec4 disco = cieloDisco(mix(x, y, alto / (alto - altoY)), normalize(v), cruces < 2, pixel, tiempo);
            luz.rgb += disco.rgb * luz.a;
            luz.a *= 1.0 - disco.a;
            cruces++;
        }
        x = y;
        alto = altoY;
    }
    luz.rgb += vec3(1.0, 0.42, 0.20) * bruma * 0.06;
    sale = normalize(v);
}

vec3 cieloApagaestrellas(vec3 direccion, float tiempo) {
    vec3 d = normalize(direccion);
    vec3 paso = fwidth(d);
    float pixel = clamp(length(paso) * 0.75, 0.0003, 0.004);

    // El agujero negro: dobla la luz de lo que tiene detras y puede taparlo del todo.
    vec4 agujero = vec4(0.0, 0.0, 0.0, 1.0);
    vec3 lejos = d;
    float cerca = dot(d, CIELO_AGUJERO);
    if (cerca > 0.8) {
        vec2 p = vec2(dot(d, CIELO_DERECHA), dot(d, CIELO_ARRIBA)) / CIELO_RADIO;
        float r = length(p);
        if (r < 5.4) {
            float borde = pixel / CIELO_RADIO;
            float orilla = 1.0 - smoothstep(3.4, 5.3, r);
            vec3 sale;
            cieloGravedad(p, borde * 2.598, tiempo, agujero, sale);
            agujero.rgb *= 1.0 - smoothstep(4.6, 5.4, r);
            agujero.a = mix(1.0, agujero.a, 1.0 - smoothstep(4.6, 5.4, r));
            // Alrededor el cielo se oscurece un poco, para que el disco resalte. Pegado a la
            // sombra se apaga: ahi entra el cielo entero en un par de pixeles y seria puro ruido.
            agujero.a *= smoothstep(1.0 - borde, 1.0 + borde, r) * mix(0.45, 1.0, smoothstep(1.5, 5.2, r))
                * smoothstep(1.02, 1.25, r);
            // El anillo de luz pegado a la sombra, y su resplandor.
            float ancho = max(0.014, borde * 0.8);
            float late = 0.92 + 0.08 * sin(CIELO_TAU * tiempo / 6.0);
            float anillo = exp(-pow((r - 1.012) / ancho, 2.0));
            agujero.rgb += vec3(1.0, 0.84, 0.62) * anillo * 1.1 * late * (1.0 - 0.45 * p.x / max(r, 0.01));
            agujero.rgb += vec3(0.85, 0.26, 0.22) * 0.22 * late * exp(-max(r - 1.0, 0.0) * 1.3) * step(1.0, r) * orilla;
            vec3 dobla = CIELO_DERECHA * sale.x + CIELO_ARRIBA * sale.y + CIELO_AGUJERO * (sale.z - 1.0);
            lejos = normalize(d + dobla * orilla);
        }
    }

    vec3 c = vec3(0.0);
    // Donde el agujero tapa todo no hace falta calcular el cielo.
    if (agujero.a > 0.004) {
        // Toda la boveda da una vuelta cada 20 minutos.
        float giro = CIELO_TAU * tiempo / 1200.0;
        float cs = cos(giro), sn = sin(giro);
        vec3 b = vec3(cs * lejos.x + sn * lejos.z, lejos.y, cs * lejos.z - sn * lejos.x);
        float banda;
        c = cieloNebulosa(b, tiempo, banda);
        if (cieloEstrellas > 0.0) {
            vec3 puntos = cieloCapa(b, 110.0, 0.30 + 0.45 * banda, 0.0011, pixel, tiempo) * 0.75;
            puntos += cieloCapa(b, 47.0, 0.45, 0.0016, pixel, tiempo);
            puntos += cieloCapa(b, 13.0, 0.40, 0.0027, pixel, tiempo) * 1.5;
            puntos += cieloFugaz(d, pixel, tiempo);
            c += puntos * cieloEstrellas;
        }
        c *= agujero.a;
    }
    c += agujero.rgb;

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
