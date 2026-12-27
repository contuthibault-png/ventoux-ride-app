const g=require('@maplibre/maplibre-gl-native'),sharp=require('sharp'),fs=require('fs');const [,,f,n]=process.argv;
g.on('message',m=>console.log(n,JSON.stringify(m)));
const map=new g.Map({ratio:2,request(q,cb){fetch(q.url).then(async r=>{if(q.kind!=3)console.log(n,q.kind,r.status,q.url);if(r.status==204||r.status==404)return cb();if(!r.ok)return cb(new Error(r.status));cb(null,{data:Buffer.from(await r.arrayBuffer())})}).catch(e=>cb(e))}});
map.load(JSON.parse(fs.readFileSync(f)));
const views=[['france',5,2.6,46.7],['lille',11,3.09,50.63],['bedoin',12,5.18,44.12],['rues',15,3.0635,50.6366]];
(async()=>{for(const [v,z,x,y] of views)await new Promise(k=>map.render({zoom:z,center:[x,y],width:420,height:420},async(e,b)=>{if(e)console.log(v,'ERR',e.message);else await sharp(b,{raw:{width:840,height:840,channels:4,premultiplied:true}}).png().toFile(`/tmp/out/carte_${n}_${v}.png`);k()}));map.release()})();
