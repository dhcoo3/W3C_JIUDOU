// Convert approved icon exports and render transparent quality frames for the GM map.
const fs = require('node:fs');
const path = require('node:path');
const {raw, encode, sharp} = require('../../forest_hd/blp.cjs');

const [atlas, directory] = process.argv.slice(2);
const colors = [[72,224,117],[70,162,245],[185,108,250],[249,140,40],[245,53,70]];
const rimSize = 64;
const frames = 16;
const brightness = n => Math.max(0, Math.min(255, Math.round(n)));

function border(quality, frame, selected) {
    const data = Buffer.alloc(rimSize * rimSize * 4);
    for (let y = 0; y < rimSize; y++) for (let x = 0; x < rimSize; x++) {
        const edge = Math.min(x, y, rimSize - 1 - x, rimSize - 1 - y);
        const corner = Math.max(Math.min(x, rimSize - 1 - x), Math.min(y, rimSize - 1 - y)) < 10;
        if (selected ? (!corner || edge > 1) : (edge > 3)) continue;
        const i = (y * rimSize + x) * 4;
        const a = ((Math.atan2(y - 31.5, x - 31.5) / Math.PI / 2) + 1) % 1;
        const copies = quality === 5 ? 2 : 1;
        const phase = ((a * copies - frame / frames) % 1 + 1) % 1;
        const distance = Math.min(phase, 1-phase);
        const light = quality >= 4 ? 0.79 * Math.max(0, 1-distance*10)**2 : 0;
        const color = selected ? [255,243,201] : colors[quality-1];
        for (let c = 0; c < 3; c++) data[i+c] = brightness(color[c] * (edge===3 ? 0.60 : 1) + (255-color[c])*light);
        data[i+3] = edge===3 ? 185 : 255;
    }
    return sharp(data, raw(rimSize,rimSize));
}

async function run() {
    const img = sharp(atlas);
    const {width,height} = await img.metadata();
    if (width !== 1254 || height !== 1254) throw Error('Unexpected six by six source atlas');
    for (let i=0;i<36;i++) {
        await encode(path.join(directory,'seal'+String(i+1).padStart(2,'0')),
            img.clone().extract({left: (i%6)*209+2,top: Math.floor(i/6)*209+2,width:205,height:205}).resize(128,128), true);
    }
    for (let q=1;q<=5;q++) {
        for(let frame=0;frame<(q>=4?frames:1);frame++) {
            await encode(path.join(directory,'rim'+q+'_'+frame),border(q,frame,false));
        }
    }
    await encode(path.join(directory,'selection'),border(1,0,true));
    if (fs.readdirSync(directory).filter(p=>p.endsWith('.blp')).length !== 72) throw Error('Unexpected BLP list');
}
run().catch(err=>{console.error(err);process.exitCode=1});
