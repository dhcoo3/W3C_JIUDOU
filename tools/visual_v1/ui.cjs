// Use the same HD settings as the game, including disabled HUD icons.
require('../forest_hd/build.cjs').images('',true).catch(e=>{console.error(e);process.exitCode=1})
