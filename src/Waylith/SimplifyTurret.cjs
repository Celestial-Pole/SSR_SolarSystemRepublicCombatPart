//离线减面只折叠当前刚体内部的边，顶点坐标、法线和图集坐标均沿用原值。
const { MeshoptSimplifier } = require('meshoptimizer/simplifier');
const [mesh, vertices, parts] = JSON.parse(require('node:fs').readFileSync(0, 'utf8'));

//长条硬面和箱体的图集分区密集，远景比圆柱形分件保留更多倒角。
const budget = mesh.startsWith('Railgun') ? [0.72, 0.48, 0.32, 0.21]
    : /Sentry|CIWS/.test(mesh) ? [0.56, 0.31, 0.17, 0.09]
    : /Launcher|Box|Artillery/.test(mesh) ? [0.66, 0.40, 0.24, 0.14]
    : [0.60, 0.34, 0.19, 0.10];
//机关炮顶部有相互独立的凸起，限制最远档误差，避免它们被整体删去。
const errors = [0.004, 0.012, 0.031, mesh === 'EMAutocannon_Rigged' ? 0.052 : 0.075];

//锁定三个轴的极值点，防止细长部件和活动端点缩短。
function simplify(indices) {
    const source = [], local = new Map(), shared = new Map();
    //部分导出器逐面复制了相同顶点。只合并位置、法线和 UV 完全相同的副本。
    for (const v of new Set(indices)) {
        const key = vertices[v].join(',');
        if (!shared.has(key)) {
            shared.set(key, source.length);
            source.push(v);
        }
        local.set(v, shared.get(key));
    }
    const triangles = Uint32Array.from(indices, v => local.get(v));
    const positions = Float32Array.from(source.flatMap(i => vertices[i].slice(0, 3)));
    const attributes = Float32Array.from(source.flatMap(i => vertices[i].slice(3)));
    const locks = new Uint8Array(source.length);
    for (let axis = 0; axis < 3; axis++) {
        let min = 0, max = 0;
        for (let i = 1; i < source.length; i++) {
            if (positions[3*i+axis] < positions[3*min+axis]) min = i;
            if (positions[3*i+axis] > positions[3*max+axis]) max = i;
        }
        locks[min] = locks[max] = 1;
    }
    //保留索引拓扑中的 UV 岛、硬法线接缝和边界。四档各自从原网格折叠。
    return budget.map((ratio, level) => {
        const error = errors[level];
        const target = Math.max(12, Math.floor(indices.length * ratio / 3)) * 3;
        if (indices.length <= target) return indices;
        const [result] = MeshoptSimplifier.simplifyWithAttributes(triangles, positions, 3,
            attributes, 5, [0.35, 0.35, 0.35, 3, 3], locks, target, error, ['Prune']);
        return Array.from(result, i => source[i]);
    });
}

MeshoptSimplifier.ready.then(() => process.stdout.write(JSON.stringify(parts.map(simplify))));
