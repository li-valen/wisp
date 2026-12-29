/// What is drawn of a model, one after the other. It is compiled when the first model is drawn, so the app needs no file of its own for it.
///
/// First, which part is where and how far away (`near`), and where its shadow falls (`fallen`). Then on the paper: the shadow (`shadow`), the paint with its shading by
/// the pen (`paint`), and the strokes, each of which looks up along its way whether something stands before it (`ribbon`, `stroke`).
enum ModelShaders {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct View {
        float4 right, up, back;  // and how strong the shadow is
        float4 center;   // and the distance
        float4 frame;    // the middle and the size, in pixels
        float4 measure;  // focus, pixels for a point, reach of the model, whether a part is lit
        float4 sun;      // where the light comes from, and the height of the ground
        float4 ink, softInk, accent, paper;
    };
    struct Part {
        float4 x, y, z, shift;
        float4 light, half_, shade, cut;
        float4 traits;   // number, lit, how much the pen shades it, how much it covers
    };
    struct Corner { packed_float3 place, normal; float hatch, cut, pen; };
    struct Skin {
        float4 position [[position]];
        float3 place, normal, own;
        float hatch, cut, pen, depth;
        float number [[flat]];
    };

    static float3 moved(constant Part &part, float3 p) { return part.x.xyz * p.x + part.y.xyz * p.y + part.z.xyz * p.z; }

    static float4 onPaper(constant View &view, float3 place, thread float &depth) {
        float3 from = place - view.center.xyz;
        depth = view.center.w - dot(from, view.back.xyz);
        float2 pixel = float2(dot(from, view.right.xyz), -dot(from, view.up.xyz)) * view.measure.x / depth + view.frame.xy;
        float2 spot = pixel / view.frame.zw * 2 - 1;
        float near = view.center.w * 0.3, far = view.center.w * 2;
        return float4(spot.x * depth, -spot.y * depth, far * (depth - near) / (far - near), depth);
    }

    vertex Skin skin(uint id [[vertex_id]], const device Corner *corners [[buffer(0)]], constant View &view [[buffer(1)]], constant Part &part [[buffer(2)]]) {
        Corner corner = corners[id];
        Skin out;
        out.own = float3(corner.place);
        out.place = moved(part, out.own) + part.shift.xyz;
        out.normal = moved(part, float3(corner.normal));
        out.position = onPaper(view, out.place, out.depth);
        out.hatch = corner.hatch; out.cut = corner.cut; out.pen = corner.pen; out.number = part.traits.x;
        return out;
    }

    // MARK: How far

    fragment float2 near(Skin in [[stage_in]]) { return float2(in.depth, in.number); }

    // MARK: The shadow on the ground

    vertex Skin fallen(uint id [[vertex_id]], const device Corner *corners [[buffer(0)]], constant View &view [[buffer(1)]], constant Part &part [[buffer(2)]]) {
        Skin out;
        out.own = float3(corners[id].place);
        float3 place = moved(part, out.own) + part.shift.xyz;
        out.place = place - view.sun.xyz * (max(place.y - view.sun.w, 0.0) / view.sun.y);
        out.position = onPaper(view, out.place, out.depth);
        out.normal = float3(0, 1, 0);
        out.hatch = 0; out.cut = 0; out.pen = 0; out.number = 0;
        return out;
    }

    fragment float mark(Skin in [[stage_in]]) { return 1; }

    struct Sheet { float4 position [[position]]; float2 place; };
    vertex Sheet sheet(uint id [[vertex_id]]) {
        float2 corner = float2(id == 1 ? 3 : -1, id == 2 ? 3 : -1);
        return { float4(corner, 0, 1), float2(corner.x + 1, 1 - corner.y) / 2 };
    }

    // One wash with a wide brush: it rounds off the small steps of what it is the shadow of.
    fragment float4 shadow(Sheet in [[stage_in]], constant View &view [[buffer(1)]], texture2d<float> fallen [[texture(0)]]) {
        constexpr sampler soft(filter::linear, address::clamp_to_edge);
        float wet = 0;
        for (int step = 0; step < 40; step++) {
            float angle = step * 2.39996, radius = sqrt((step + 0.5) / 40.0) * 7 * view.measure.y;
            wet += fallen.sample(soft, in.place + float2(cos(angle), sin(angle)) * radius / view.frame.zw).x / 40;
        }
        return float4(view.ink.rgb, 1) * 0.088 * view.right.w * smoothstep(0.16, 0.5, wet);
    }

    // MARK: The paint

    static float chance(float3 p) { return fract(sin(dot(p, float3(127.1, 311.7, 74.7))) * 43758.5453); }
    static float drift(float3 p) {
        float3 cell = floor(p), t = fract(p);
        t = t * t * (3 - 2 * t);
        float low = mix(mix(chance(cell), chance(cell + float3(1, 0, 0)), t.x), mix(chance(cell + float3(0, 1, 0)), chance(cell + float3(1, 1, 0)), t.x), t.y);
        float high = mix(mix(chance(cell + float3(0, 0, 1)), chance(cell + float3(1, 0, 1)), t.x), mix(chance(cell + float3(0, 1, 1)), chance(cell + float3(1, 1, 1)), t.x), t.y);
        return mix(low, high, t.z) * 2 - 1;
    }

    // How much of the sky is hidden by what stands close by.
    static float nook(float2 pixel, float depth, constant View &view, texture2d<float> known) {
        float hidden = 0;
        for (int step = 0; step < 24; step++) {
            float angle = step * 2.39996, radius = sqrt((step + 0.5) / 24.0) * 18 * view.measure.y;
            float2 at = clamp(pixel + float2(cos(angle), sin(angle)) * radius, float2(0), view.frame.zw - 1);
            float before = (depth - known.read(uint2(at)).x) / view.measure.z;
            hidden += smoothstep(0.012, 0.06, before) * (1 - smoothstep(0.12, 0.3, before));
        }
        return hidden / 24;
    }

    // Lines of the pen across a form, thicker the darker it is. When they come too close together, every other one ends.
    static float hatched(float across, float dark, float gap, float pixels) {
        float spread = max(fwidth(across), 1e-6), wanted = gap * spread;
        float level = log2(wanted * 64), whole = ceil(level), rest = whole - level;
        float space = exp2(whole) / 64;
        float u = across / space, number = floor(u + 0.5), line = abs(u - number) * space / spread;
        bool isOdd = fract(number / 2) > 0.25;
        float strength = isOdd ? smoothstep(0.0, 0.75, rest) : 1;
        float width = dark * gap * 0.2 * strength;
        return smoothstep(0.0, 1.0, width - line + 0.5) * smoothstep(0.0, 0.35 * pixels, width);
    }

    fragment float4 paint(
        Skin in [[stage_in]], bool isFront [[front_facing]], constant View &view [[buffer(1)]], constant Part &part [[buffer(2)]], texture2d<float> known [[texture(0)]]
    ) {
        float3 normal = normalize(in.normal) * (isFront ? 1 : -1);
        float3 seen = float3(dot(normal, view.right.xyz), dot(normal, view.up.xyz), dot(normal, view.back.xyz));
        float3 own = in.own / view.measure.z;
        // The brush is unsteady along a round form. A flat side gets one even wash.
        bool isRound = length(fwidth(in.normal)) > 1e-5;
        float unsteady = isRound ? drift(own * 5) * 0.05 + drift(own * 17) * 0.02 : 0;
        float hidden = nook(in.position.xy, in.depth, view, known);
        if (!isRound) { hidden = 0.5 * smoothstep(0.12, 0.5, hidden); }
        float bright = dot(seen, normalize(float3(-0.38, 0.62, 0.69))) - hidden * 0.95 + unsteady;
        bool isCut = in.cut > 0.5;
        if (isCut) { bright = 0.62 - hidden * 0.5; }

        float3 color = mix(part.shade.rgb, part.half_.rgb, smoothstep(-0.1, -0.03, bright));
        color = mix(color, part.light.rgb, smoothstep(0.27, 0.33, bright));
        if (isCut) { color = mix(part.half_.rgb, part.cut.rgb, smoothstep(0.3, 0.36, bright)); }
        color *= 1 + 0.022 * drift(own * 3.1);

        float pixels = view.measure.y;
        float dark = saturate((0.2 - bright) / 0.95);
        float wave = drift(own * 6) * 0.012 * view.measure.z;
        float pen = hatched(in.hatch + wave, isCut ? 0.13 : dark, 4.2 * pixels, pixels) * part.traits.z * in.pen;
        color = mix(color, view.ink.rgb, pen * 0.62);

        // Light needs no shading.
        if (part.traits.z < 0.01) { color = part.light.rgb; }
        if (view.measure.w > 0.5 && part.traits.y < 0.5) { color = mix(color, view.paper.rgb, 0.5); }
        return float4(color, 1) * part.traits.w;
    }

    // MARK: The strokes

    struct StrokeCorner { float2 spine, side, truth, way; float across, beyond, halfWidth, depth, lean, part, lit, spare; };
    struct Stroke {
        float4 position [[position]];
        float across, beyond, halfWidth, depth, seen;
        float lit [[flat]];
    };

    // How much of a short piece of the line around a place on it can be seen, from 0 to 1, so that a line close to an edge does not come and go in dots. The line of a round form lies on its very edge, so it is there if nothing stands
    // before it on either side.
    static float seen(StrokeCorner line, constant View &view, texture2d<float> known) {
        float reach = view.measure.z, pixels = view.measure.y, sum = 0;
        float2 along = line.way, across = float2(-along.y, along.x), limit = view.frame.zw - 1;
        for (int piece = -3; piece <= 3; piece++) {
            float depth = line.depth + line.lean * piece * 1.2 * pixels;
            float2 on = line.truth + along * piece * 1.2 * pixels;
            bool isSeen = false, isBehind = false;
            for (int step = -1; step <= 1; step++) {
                isSeen = isSeen || known.read(uint2(clamp(on + across * step * 1.3 * pixels, float2(0), limit))).x > depth - 0.006 * reach;
            }
            // It ends a little before something else that stands in front of it.
            for (int step = 0; step < 4; step++) {
                float2 way = step == 0 ? along : step == 1 ? -along : step == 2 ? across : -across;
                float2 other = known.read(uint2(clamp(on + way * 2.6 * pixels, float2(0), limit))).xy;
                isBehind = isBehind || (other.y >= 0 && other.y != line.part && other.x < depth - 0.07 * reach);
            }
            sum += isSeen && !isBehind ? 1.0 / 7 : 0;
        }
        return sum;
    }

    vertex Stroke ribbon(
        uint id [[vertex_id]], const device StrokeCorner *corners [[buffer(0)]], constant View &view [[buffer(1)]], texture2d<float> known [[texture(0)]]
    ) {
        StrokeCorner corner = corners[id];
        Stroke out;
        float2 spot = (corner.spine + corner.side) / view.frame.zw * 2 - 1;
        out.position = float4(spot.x, -spot.y, 0, 1);
        out.across = corner.across; out.beyond = corner.beyond; out.halfWidth = corner.halfWidth; out.depth = corner.depth;
        out.seen = seen(corner, view, known);
        out.lit = corner.lit;
        return out;
    }

    // Where it goes behind something the pen is lifted, so the line gets thinner and ends.
    fragment float4 stroke(Stroke in [[stage_in]], constant View &view [[buffer(1)]]) {
        float there = smoothstep(0.4, 0.85, in.seen);
        if (there <= 0) { discard_fragment(); }
        float edge = length(float2(in.across, max(in.beyond, 0.0))), half_ = in.halfWidth * (0.35 + 0.65 * there);
        float cover = (1 - smoothstep(half_ - 0.55, half_ + 0.55, edge)) * saturate(there * 3);
        float far = saturate((in.depth - view.center.w) / view.measure.z * 0.5 + 0.3);
        float3 color = mix(view.ink.rgb, view.softInk.rgb, far * 0.6);
        if (in.lit > 1.5) { color = view.accent.rgb; }
        if (view.measure.w > 0.5 && in.lit < 0.5) { color = mix(color, view.paper.rgb, 0.45); }
        return float4(color, 1) * cover;
    }
    """
}
