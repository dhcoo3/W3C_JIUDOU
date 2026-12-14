// 从仓库根目录运行。每行对应一个装备系列，列从左到右为 1 至 5 级。
const {sharp, encode} = require('./blp.cjs')
const {disabled} = require('./build.cjs')
const source = 'Art/ui/equipment/source/equipment-tiers.png'
const destination = 'Build/projects/JiuDou/assets/ui/equipment/'
const series = ['w', 'a', 'b', 't', 'q', 'h', 'f']
// 原画的分隔线位置。护盾和拳刃行略矮，逐行切片以免混入相邻装备。
const xEdges = [0, 212, 424, 636, 847, 1060]
const yEdges = [0, 210, 422, 634, 846, 1047, 1252, 1484]

async function build() {
  const atlas = sharp(source)
  const {width, height} = await atlas.metadata()
  if (width !== xEdges.at(-1) || height !== yEdges.at(-1)) throw Error('装备原画尺寸与切片位置不一致')
  for (const [row, code] of series.entries()) {
    for (let column = 0; column < 5; column++) {
      const inset = 2
      const tile = atlas.clone().extract({
        left: xEdges[column] + inset,
        top: yEdges[row] + inset,
        width: xEdges[column + 1] - xEdges[column] - 2 * inset,
        height: yEdges[row + 1] - yEdges[row] - 2 * inset,
      }).resize(256, 256, {fit: 'fill'})
      const file = destination + 'BTNjd_i0' + code + (column + 1)
      await encode(file, tile, true)
      disabled('', file)
    }
  }
}

build().catch(error => { console.error(error); process.exitCode = 1 })
