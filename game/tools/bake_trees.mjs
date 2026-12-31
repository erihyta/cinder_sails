// From the repository root:
// npm install --prefix build/trees --ignore-scripts @dgreenheck/ez-tree@1.1.0 three@0.188.0
// node game/tools/bake_trees.mjs
import { copyFileSync, writeFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const pkg = resolve('build/trees/node_modules/@dgreenheck/ez-tree');
const out = resolve('game/client/trees');
// EZ-Tree loads browser textures on import. Only request geometry here.
globalThis.document = { createElementNS: () => ({ addEventListener() {} }) };
const { Tree } = await import(pathToFileURL(pkg + '/build/ez-tree.es.js'));
copyFileSync(pkg + '/LICENSE', out + '/LICENSE.txt');

function bake(species, seed, height, branch, leaves) {
  const tree = new Tree();
  tree.options.seed = seed;
  tree.options.type = species === 'pine' ? 'evergreen' : 'deciduous';
  Object.assign(tree.options.branch, branch);
  Object.assign(tree.options.leaves, { type: species, billboard: 'single', sizeVariance: 0.33 }, leaves);
  tree.generate();
  const parts = [tree.branchesMesh.geometry, tree.leavesMesh.geometry];
  const lines = ['# Cinder Sails - EZ-Tree ' + species + ' seed ' + seed];
  parts[1].computeBoundingBox();
  const scale = height / parts[1].boundingBox.max.y;
  let first = 1;
  for (const part of parts) {
    const {position, normal, uv} = part.attributes;
    const leaf = part === parts[1];
    for (let i = 0; i < position.count; i++) {
      const p = [position.getX(i), position.getY(i), position.getZ(i)].map(v => v * scale);
      // Bend the crown normals out from the trunk to light the canopy as a whole.
      const n = leaf ? [p[0], 0.85 + p[1] * 0.22, p[2]] : [normal.getX(i),normal.getY(i),normal.getZ(i)];
      const len = Math.hypot(...n);
      lines.push('v ' + p.map(v => v.toFixed(4)).join(' '));
      lines.push('vn ' + n.map(v => (v / len).toFixed(4)).join(' '));
      // Negative U selects bark, keeping both surfaces in one instance batch.
      lines.push('vt ' + (uv.getX(i) - (leaf ? 0 : 2)).toFixed(3) + ' ' + uv.getY(i));
    }
    for (let i = 0; i < part.index.count; i += 3) {
      const face = [0,1,2].map(j => first + part.index.getX(i + j));
      lines.push('f ' + face.map(v => [v,v,v].join('/')).join(' '));
    }
    first += position.count;
  }
  console.log(species, parts.map(p => p.index.count / 3), 'triangles (wood, leaves)');
  writeFileSync(out + '/' + species + '.obj', lines.join('\n') + '\n');
  copyFileSync(pkg + '/src/lib/assets/leaves/' + species + '_color.png', out + '/' + species + '.png');
}

const crown = {
  levels: 2, children: [7, 3], length: [13, 6.4, 3.9], angle: [0, 56, 46],
  start: [0, 0.49, 0.18], gnarliness: [0.07, 0.19, 0.22],
  radius: [0.83, 0.56, 0.41], sections: [5, 3, 1], segments: [5, 3, 3],
};
bake('oak', 311, 7.3, crown, {count: 6, start: 0.05, size: 5.3, angle: 51});
bake('aspen', 875, 8.3, {...crown, angle: [0, 38, 39], length: [14, 6.4, 4.5]},
    {count: 6, start: 0.06, size: 5.9, angle: 49});
bake('pine', 137, 8.5, {
  levels: 1, children: [41], length: [23, 8.7], angle: [0, 103],
  start: [0, 0.245], gnarliness: [0.025, 0.13], radius: [0.61, 0.34],
  sections: [8, 1], segments: [5, 3],
}, {count: 5, start: 0, size: 3.65, angle: 32});
