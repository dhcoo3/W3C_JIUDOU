// Run at the repository root with node tools/forest_hd/forge.cjs.
const {sharp,encode}=require('./blp.cjs')
const dir='Build/vendor/assets/war3mapUI/jiudou_rogue_reward/assets/camp-'
const gradient=(id,colors)=>'<linearGradient id="'+id+'" x2="0" y2="1">'+colors.split(' ').map((c,i,a)=>'<stop offset="'+i/(a.length-1)+'" stop-color="#'+c+'"/>').join('')+'</linearGradient>'
const defs=gradient('rim','ffe7ac 90633a 49311e c79552 ffe4a1 835126')+
 gradient('gold','ffffdf ffe299 c37d36 874420')+gradient('dark','145452 061d21 04100f')+
 gradient('jade','46f6da 149f94 054a52')+gradient('red','491c1a 321415 1c1011')
async function write(name,w,h,body){
 const svg='<svg xmlns="http://www.w3.org/2000/svg" width="'+w+'" height="'+h+'"><defs>'+defs+'</defs>'+body+'</svg>'
 await encode(dir+name,sharp(Buffer.from(svg)))
}
function hammer(on){
 const border=on?'#91fff3':'url(#rim)'
 return '<path d="M20 4H108L124 20V108L108 124H20L4 108V20Z" fill="#071111" stroke="#130e08" stroke-width="7"/>'+
 '<path d="M22 8H106L120 22V106L106 120H22L8 106V22Z" fill="url(#'+(on?'jade':'dark')+')" stroke="'+border+'" stroke-width="8"/>'+
 '<path d="M18 45V26L26 18H45M83 110H102L110 102V83" stroke="#efcc81" stroke-width="3" fill="none"/>'+
 '<g transform="rotate(42 64 64)" stroke="#291709" stroke-width="4" stroke-linejoin="round">'+
 '<path d="M56 38H72L74 108L70 118H58L54 108Z" fill="#cb843d"/>'+
 '<path d="M61 60V106" stroke="#ffe69f" stroke-width="5"/>'+
 '<path d="M53 104H75V115H53Z" fill="url(#gold)"/>'+
 '<path d="M20 20H38L44 25H84L90 20H108V57H90L84 52H44L38 57H20Z" fill="url(#gold)"/>'+
 '<path d="M26 28H36M46 32H82M92 28H102" stroke="#fff8d1" stroke-width="5"/>'+
 '<path d="M52 22H76V56H52Z" fill="#71411f" stroke="#ffe4a5"/>'+
 '<path d="M64 26L74 39 64 51 54 39Z" fill="#79ffde" stroke="#104343" stroke-width="3"/></g>'
}
async function main(){
 await write('hammer',128,128,hammer(false))
 await write('hammer-on',128,128,hammer(true))
 await write('salvage',512,64,
 '<path d="M17 2H495L510 16V48L495 62H17L2 48V16Z" fill="url(#red)" stroke="url(#rim)" stroke-width="3"/>'+
 '<path d="M18 6H494L505 17V47L494 58H18L7 47V17Z" fill="none" stroke="#a65335"/>'+
 '<path d="M12 32L22 20 32 32 22 44ZM500 32L490 20 480 32 490 44Z" fill="#9b3824" stroke="url(#rim)" stroke-width="2"/>')
}
main().catch(e=>{console.error(e);process.exitCode=1})
