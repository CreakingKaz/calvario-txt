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
// El color que lo tine y cuanto se ven las estrellas.
flat in vec4 estadoCielo;
// Coseno y seno de lo que giro la boveda.
flat in vec2 giroCielo;
// La estrella fugaz: de donde sale (w: cuanto lleva, de 0 a 1; 0 si no hay) y hacia donde va.
flat in vec4 fugazSale;
flat in vec3 fugazHacia;
// Solo en el fondo: la altura del techo y cuanto avanza un rayo antes de que se corte la vista. Ver el final del otro shader.
flat in vec4 techoCielo;

out vec4 fragColor;

// El cielo de la Apagaestrellas, todo calculado en cada pixel: sin texturas que se estiren.
// Corre en toda la pantalla, tambien en placas modestas: lo que vale igual para todos los pixeles se calcula en
// rendertype_text.vsh, y aqui no van bucles largos ni ruido caro.
// Todo se repite exacto cada 1200 s, lo que tarda GameTime en dar la vuelta.

const float CIELO_TAU = 6.28318531;
// Centro del agujero negro (sur, a 38 grados de altura) y radio de su sombra, en radianes.
const vec3 CIELO_AGUJERO = vec3(0.0, 0.61588, 0.78784);
const float CIELO_RADIO = 0.098;
// Ejes del agujero en la pantalla, derecha y arriba, ya ladeados con el disco.
const vec3 CIELO_DERECHA = vec3(-0.9703, -0.1906, 0.1490);
const vec3 CIELO_ARRIBA = vec3(-0.2419, 0.7644, -0.5976);
// Hacia donde mira la cara de arriba del disco, en esos ejes: lo vemos casi de canto, 9 grados desde arriba.
const vec3 CIELO_CARA = vec3(0.0, 0.98769, -0.15643);

float cieloAzar(vec2 p) {
    vec3 q = fract(p.xyx * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

vec3 cieloAzar3(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.xxy + p.yxx) * p.zyx);
}

// Nubes con ondas en vez de ruido al azar: cuesta varias veces menos. Las ondas son parabolas que imitan al seno y al coseno, mas
// baratas que los de verdad en las placas integradas. p va en vueltas.
float cieloOnda(vec3 p) {
    vec3 s = fract(p) - 0.5;
    vec3 c = fract(p.yzx + 0.25) - 0.5;
    return dot(s * (16.0 * abs(s) - 8.0), c * (16.0 * abs(c) - 8.0));
}

// Cada octava va girada y 1.9 veces mas fina, para que no se vea la repeticion.
const mat3 CIELO_GIRO = mat3(0.00, 1.52, 1.14, -1.52, 0.684, -0.912, -1.14, -0.912, 1.216);

vec3 cieloNebulosa(vec3 d, float tiempo, out float banda) {
    vec3 p = d * 0.6525 + vec3(0.207, 0.748, 0.4615);
    float a = cieloOnda(p);
    p = CIELO_GIRO * p + a * 0.0875;
    float b = cieloOnda(p);
    float n1 = 0.5 + 0.105 * a + 0.060 * b;
    p = CIELO_GIRO * p + b * 0.0955;
    float e = cieloOnda(p);
    p = CIELO_GIRO * p + e * 0.0875;
    float f = cieloOnda(p);
    p = CIELO_GIRO * p + f * 0.0716;
    float n2 = 0.5 + 0.050 * b + 0.085 * e + 0.050 * f + 0.026 * cieloOnda(p);

    // La franja: un circulo entero alrededor, torcido por las nubes.
    float h = dot(d, vec3(0.5145, 0.6860, -0.5145)) + (n1 - 0.5) * 0.42;
    float h2 = h * h;
    banda = exp(-h2 * 26.0);
    float nucleo = exp(-h2 * 150.0);
    float respira = 0.94 + 0.06 * sin(CIELO_TAU * tiempo / 24.0);

    vec3 c = mix(vec3(0.030, 0.020, 0.085), vec3(0.075, 0.035, 0.165), smoothstep(0.25, 0.75, n1));
    c += vec3(0.044, 0.060, 0.200) * smoothstep(0.42, 0.78, n2);
    c += vec3(0.030, 0.260, 0.310) * (smoothstep(0.50, 0.80, 1.0 - n1) * smoothstep(0.35, 0.75, n2));
    c += vec3(0.330, 0.130, 0.560) * (banda * (0.20 + 0.95 * n2 * n2) * respira);
    c += vec3(0.680, 0.340, 0.527) * (nucleo * smoothstep(0.30, 0.80, n2) * respira);
    // Polvo oscuro por el medio de la franja.
    float q = (h + (n2 - 0.5) * 0.16) * 24.0;
    return c * (1.0 - 0.72 * exp(-q * q) * smoothstep(0.35, 0.60, n1 + 0.10));
}

// Una estrella como mucho por celda, siempre lejos del borde: no hay que mirar las celdas vecinas.
// uv: posicion en la cara del cubo, de -1 a 1. Casi todos los pixeles salen en el primer if.
vec3 cieloCapa(vec2 uv, float cara, float celdas, float cuantas, float radio, float pixel, float tiempo) {
    vec2 g = (uv * 0.5 + 0.5) * celdas;
    vec2 celda = floor(g);
    vec3 h = cieloAzar3(vec3(celda, cara + celdas));
    // Distancia en radianes, corregida por lo que el cubo estira: la estrella sale redonda en todas partes.
    vec2 v = (g - celda - 0.2 - 0.6 * h.xy) * (2.0 / celdas);
    float k = 1.0 / (1.0 + dot(uv, uv));
    float t = dot(uv, v) * k;
    float dist2 = dot(v, v) * k - t * t;
    float tope = max(radio, pixel * 0.9) * 4.4;
    if (h.z > cuantas || dist2 > tope * tope) return vec3(0.0);

    vec3 s = cieloAzar3(vec3(celda.yx + 57.0, cara + celdas + 9.0));
    float r = radio * (0.6 + 0.4 * s.x);
    // Nunca mas chica que un pixel (parpadearia al girar la camara): se apaga en vez de achicarse.
    float visto = max(r, pixel * 0.9);
    float brillo = (0.25 + 0.75 * s.x * s.x * s.x) * mix(1.0, r / visto, 0.6);
    float halo = max(1.0 - dist2 / (visto * visto * 19.0), 0.0);
    float luz = 1.0 - smoothstep(visto * 0.25, visto, sqrt(dist2)) + 0.12 * halo * halo * halo;
    float titila = 0.78 + 0.22 * sin(CIELO_TAU * (floor(120.0 + 480.0 * s.y) * tiempo / 1200.0 + s.z));
    vec3 color = s.z < 0.6 ? mix(vec3(0.72, 0.80, 1.0), vec3(1.0), s.z / 0.6)
                           : mix(vec3(1.0, 0.95, 0.88), vec3(1.0, 0.72, 0.86), (s.z - 0.6) / 0.4);
    return color * (luz * brillo * titila);
}

// La fugaz de ahora, si hay. De donde sale y hacia donde va lo decide el otro shader.
vec3 cieloFugaz(vec3 d, float pixel) {
    float va = fugazSale.w;
    if (va <= 0.0 || dot(d, fugazSale.xyz) < 0.6) return vec3(0.0);
    float y = dot(d, cross(fugazSale.xyz, fugazHacia));
    if (abs(y) > 0.02) return vec3(0.0);
    float x = dot(d, fugazHacia) - va * 0.42;
    float cola = 0.16 * smoothstep(0.0, 0.3, va);
    float largo = clamp(1.0 + x / max(cola, 0.001), 0.0, 1.0) * (1.0 - smoothstep(0.0, 0.003, x));
    float ancho = max(0.0016 * largo, pixel * 0.8);
    float luz = largo * largo * exp(-y * y / (ancho * ancho)) + 0.8 * exp(-(x * x + y * y) / 0.000012);
    return vec3(0.85, 0.90, 1.0) * luz * 1.6 * smoothstep(0.0, 0.1, va) * (1.0 - smoothstep(0.65, 1.0, va));
}

// Un aro del disco: manchas a lo largo, que giran mas rapido cuanto mas adentro. vuelta: el angulo, de 0 a 1.
float cieloAro(float aro, float porRadio, float vuelta, float manchas, float tiempo) {
    float r = aro / porRadio;
    float x = fract(vuelta + cieloAzar(vec2(aro, manchas)) + floor(649.0 / (r * sqrt(r))) * tiempo / 1200.0) * manchas;
    float i = floor(x), f = x - i;
    return mix(cieloAzar(vec2(i, aro)), cieloAzar(vec2(i + 1.0 < manchas ? i + 1.0 : 0.0, aro)), f * f * (3.0 - 2.0 * f));
}

float cieloHilos(float r, float porRadio, float vuelta, float manchas, float tiempo) {
    float x = r * porRadio, i = floor(x), f = x - i;
    return mix(cieloAro(i, porRadio, vuelta, manchas, tiempo), cieloAro(i + 1.0, porRadio, vuelta, manchas, tiempo), f * f * (3.0 - 2.0 * f));
}

// Un punto del disco, a r radios del agujero (de 2.6 a 11.5). lugar: hacia que lado, en el plano del disco. acerca: cuanto viene
// hacia nosotros. junto: cuanto disco entra en un pixel. rgb = luz, a = cuanto tapa lo de detras.
vec4 cieloDisco(float r, vec2 lugar, float acerca, float junto, float tiempo) {
    float forma = smoothstep(2.6, 3.3, r) * (1.0 - smoothstep(6.0, 11.5, r));
    float vuelta = atan(lugar.y, lugar.x) / CIELO_TAU;
    // Donde se ve de canto los hilos finos se borran, para que no salgan dientes.
    float gas = 0.5 + 0.62 * (1.0 - smoothstep(0.25, 0.8, junto * 1.8)) * (cieloHilos(r, 1.8, vuelta, 9.0, tiempo) - 0.5);
    float fino = 0.44 * (1.0 - smoothstep(0.25, 0.8, junto * 6.0));
    if (fino > 0.0) gas += fino * (cieloHilos(r, 6.0, vuelta, 17.0, tiempo) - 0.5);
    gas = smoothstep(0.20, 0.80, gas);
    float calor = clamp((11.5 - r) / 8.5, 0.0, 1.0);
    // El lado que viene hacia nosotros brilla mas y mas blanco; el que se va, menos y mas rojo.
    float g = 1.0 / (1.0 - 1.1 * acerca);
    float t = calor * g;
    vec3 color = mix(vec3(0.62, 0.10, 0.30), vec3(1.0, 0.36, 0.10), smoothstep(0.10, 0.50, t));
    color = mix(color, vec3(1.0, 0.80, 0.48), smoothstep(0.45, 0.95, t));
    color = mix(color, vec3(1.0, 0.96, 0.92), smoothstep(1.00, 1.50, t));
    float luz = forma * (0.05 + 1.25 * gas * gas) * (0.22 + 2.6 * calor * calor * calor) * g * g;
    return vec4(color * luz, forma * clamp(0.30 + 0.85 * gas, 0.0, 0.97));
}

// El agujero. p: posicion en la pantalla, en radios de la sombra. rgb = lo que brilla, a = cuanto se ve lo de detras.
// Cada rayo se dobla dentro de un plano y cruza el disco en un angulo que se sabe de antemano. Asi que solo hay que seguir
// u = 1 / distancia segun el angulo, que es un numero, hasta ese cruce y, cerca de la sombra, hasta el siguiente media vuelta
// despues. De ahi salen el disco de delante, el arco de arriba y el de abajo.
vec4 cieloAgujero(vec2 p, float r, float pixel, float tiempo) {
    vec2 e = p / r;
    float fi = atan(-0.15643, 0.98769 * e.y);
    if (fi < 0.0) fi += 3.14159265;
    float cf = cos(fi), sf = sin(fi);
    // El punto del cruce, visto desde el agujero, y hacia donde avanza el rayo ahi.
    vec3 x = vec3(e * sf, -cf);
    vec3 y = vec3(e * cf, sf);
    vec2 lugar = vec2(x.x, 0.15643 * x.y + 0.98769 * x.z);
    float roce = abs(dot(y, CIELO_CARA));
    float corre = dot(cross(CIELO_CARA, x), y);

    vec4 luz = vec4(0.0, 0.0, 0.0, 1.0);
    float u = 0.0, du = 1.0 / (r * 2.598);
    float paso = fi / 9.0;
    int cruces = r < 2.3 ? 2 : 1;
    for (int c = 0; c < cruces; c++) {
        for (int i = 0; i < 9; i++) {
            float m = u + du * paso * 0.5;
            du += (1.5 * m * m - m) * paso;
            u = min(m + du * paso * 0.5, 1.5);
        }
        if (u <= 0.0) break;
        if (u > 0.087 && u < 0.385) {
            float lado = u / sqrt(u * u + du * du);
            float junto = pixel * (0.3 + abs(lugar.y) / max(roce * lado, 0.05));
            vec4 disco = cieloDisco(1.0 / u, lugar, -corre * lado * sqrt(0.5 * u), junto, tiempo);
            // Pegado a la sombra, el disco de detras entra entero en menos de un pixel: se apaga antes de que salgan puntos.
            disco *= mix(1.0, smoothstep(1.06, 1.22, r), c == 1 ? 1.0 : smoothstep(1.6, 2.3, fi));
            luz.rgb += disco.rgb * luz.a;
            luz.a *= 1.0 - disco.a;
        }
        if (u > 1.0) break;
        paso = 3.14159265 / 9.0;
        lugar = -lugar;
    }
    return luz;
}

vec3 cieloApagaestrellas(vec3 d, float tiempo, float estrellas) {
    vec3 cambia = fwidth(d);
    float pixel = clamp(length(cambia) * 0.75, 0.0003, 0.004);

    vec4 agujero = vec4(0.0, 0.0, 0.0, 1.0);
    vec3 lejos = d;
    if (dot(d, CIELO_AGUJERO) > 0.84) {
        vec2 p = vec2(dot(d, CIELO_DERECHA), dot(d, CIELO_ARRIBA)) / CIELO_RADIO;
        float r = max(length(p), 0.001);
        if (r < 5.3) {
            float borde = pixel / CIELO_RADIO;
            float orilla = 1.0 - smoothstep(3.4, 5.3, r);
            agujero = cieloAgujero(p, r, borde * 2.598, tiempo);
            // Alrededor el cielo se oscurece un poco, para que el disco resalte. Pegado a la sombra se apaga: ahi entra el cielo
            // entero en un par de pixeles y seria puro ruido.
            agujero.a *= smoothstep(1.02, 1.25, r) * mix(0.45, 1.0, smoothstep(1.5, 5.2, r));
            // El anillo de luz pegado a la sombra, y su resplandor.
            float late = 0.92 + 0.08 * sin(CIELO_TAU * tiempo / 6.0);
            float anillo = (r - 1.012) / max(0.014, borde * 0.8);
            agujero.rgb += vec3(1.0, 0.84, 0.62) * (exp(-anillo * anillo) * 1.1 * late * (1.0 - 0.45 * p.x / r));
            if (r > 1.0) agujero.rgb += vec3(0.187, 0.057, 0.048) * (late * exp(1.3 - 1.3 * r) * orilla);
            // Cuanto dobla la gravedad un rayo que pasa a esa distancia: ajustado a la cuenta exacta, con menos de 1% de error.
            float q = min(1.0 / r, 0.995);
            float dobla = -log(1.0 - q) + q * (-0.2302 + q * (0.0150 - 0.1690 * q));
            vec3 haciaFuera = (CIELO_DERECHA * p.x + CIELO_ARRIBA * p.y) / r;
            lejos = normalize(d + (CIELO_AGUJERO * (cos(dobla) - 1.0) - haciaFuera * sin(dobla)) * orilla);
        }
    }

    vec3 c = vec3(0.0);
    // Donde el agujero tapa todo no hace falta calcular el cielo.
    if (agujero.a > 0.01) {
        // Toda la boveda da una vuelta cada 20 minutos.
        vec3 b = vec3(giroCielo.x * lejos.x + giroCielo.y * lejos.z, lejos.y, giroCielo.x * lejos.z - giroCielo.y * lejos.x);
        float banda;
        c = cieloNebulosa(b, tiempo, banda);
        if (estrellas > 0.0) {
            vec3 a = abs(b);
            vec3 q = a.x > a.y && a.x > a.z ? b.yzx : (a.y > a.z ? b.zxy : b);
            float cara = (a.x > a.y && a.x > a.z ? 20.0 : (a.y > a.z ? 40.0 : 60.0)) + (q.z < 0.0 ? 7.0 : 0.0);
            vec2 uv = q.xy / abs(q.z);
            vec3 puntos = cieloCapa(uv, cara, 110.0, 0.30 + 0.45 * banda, 0.0011, pixel, tiempo) * 0.75;
            puntos += cieloCapa(uv, cara, 47.0, 0.45, 0.0016, pixel, tiempo);
            puntos += cieloCapa(uv, cara, 13.0, 0.40, 0.0027, pixel, tiempo) * 1.5;
            puntos += cieloFugaz(d, pixel);
            c += puntos * estrellas;
        }
        c *= agujero.a;
    }
    c += agujero.rgb;

    // Suaviza los blancos y rompe las franjas de los degradados.
    c = 1.0 - exp(-c * 1.35);
    return c + (cieloAzar(gl_FragCoord.xy) - 0.5) / 255.0;
}

void main() {
    if (claseCielo == 1) {
        // Donde ya pinta el techo no se calcula dos veces el mismo cielo.
        if (techoCielo.x > 0.0 && miraCielo.y > 0.0) {
            float t = techoCielo.x / miraCielo.y;
            if (t * max(abs(miraCielo.x), abs(miraCielo.z)) < 2900.0 && t * dot(miraCielo, techoCielo.yzw) < 1.0) discard;
        }
        fragColor = vec4(cieloApagaestrellas(normalize(miraCielo), GameTime * 1200.0, estadoCielo.a) * estadoCielo.rgb, 1.0);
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
