"""Génère les deux fonds de carte Ventoux (jour et nuit) sur les tuiles OpenFreeMap."""
import json
def style(n, c):
    S='openmaptiles'
    def lay(id,t,sl=None,f=None,paint=None,layout=None,mn=None,mx=None):
        d={'id':id,'type':t}
        if sl:d['source']=S;d['source-layer']=sl
        if f:d['filter']=f
        if mn is not None:d['minzoom']=mn
        if mx is not None:d['maxzoom']=mx
        d['paint']=paint or {}
        if layout:d['layout']=layout
        return d
    cl=lambda *v:['match',['get','class'],list(v),True,False]
    w=lambda *st:['interpolate',['exponential',1.45],['zoom']]+[x for p in st for x in p]
    R={'line-cap':'round','line-join':'round'}
    name=['coalesce',['get','name:fr'],['get','name:latin'],['get','name']]
    txt=lambda col,halo=1.3:{'text-color':col,'text-halo-color':c['halo'],'text-halo-width':halo,'text-halo-blur':.4}
    F=lambda b=False:['Noto Sans Bold' if b else 'Noto Sans Regular']
    L=[lay('fond','background',paint={'background-color':c['bg']}),
     lay('bati','fill','landuse',cl('residential','suburb','neighbourhood'),{'fill-color':c['town'],'fill-opacity':['interpolate',['linear'],['zoom'],8,.5,13,1]}),
     lay('bois','fill','landcover',cl('wood'),{'fill-color':c['wood'],'fill-opacity':.9}),
     lay('herbe','fill','landcover',cl('grass'),{'fill-color':c['grass'],'fill-opacity':.7}),
     lay('parc','fill','park',None,{'fill-color':c['grass'],'fill-opacity':.35}),
     lay('eau','fill','water',None,{'fill-color':c['water']}),
     lay('rivieres','line','waterway',cl('river','canal'),{'line-color':c['water'],'line-width':w((8,.6),(14,2.4),(18,8))},R,8),
     lay('batiments','fill','building',None,{'fill-color':c['build'],'fill-opacity':['interpolate',['linear'],['zoom'],14.5,0,16,.8]},None,14.5),
     lay('sentiers','line','transportation',['all',cl('path','track'),['!=',['get','subclass'],'cycleway']],{'line-color':c['path'],'line-width':w((13,.7),(16,1.6),(19,4)),'line-dasharray':[2.2,1.8],'line-opacity':['interpolate',['linear'],['zoom'],12.8,0,14,.9]},{'line-join':'round'},12.8),
     lay('rail','line','transportation',cl('rail'),{'line-color':c['rail'],'line-width':w((9,.5),(16,1.6)),'line-opacity':.7},None,9)]
    roads=[('petites',('minor','service'),c['minor'],[(12,.5),(14,2),(16,6),(19,20)],12),
           ('tertiaires',('tertiary',),c['mid'],[(9,.4),(12,1.5),(15,6),(19,24)],9),
           ('secondaires',('secondary',),c['mid'],[(8,.5),(12,2.1),(15,7.5),(19,27)],8),
           ('principales',('primary','trunk'),c['main'],[(6,.6),(10,1.8),(13,3.6),(16,10),(19,30)],6),
           ('autoroutes',('motorway',),c['moto'],[(5,.8),(10,2.4),(13,4.6),(16,12),(19,34)],5)]
    if c['case']:
        for id,k,_,st,mn in roads: L.append(lay(id+'-bord','line','transportation',cl(*k),{'line-color':c['case'],'line-width':w(*[(z,v+ (1.6 if z>11 else .7)) for z,v in st])},R,max(mn,10)))
    for id,k,col,st,mn in roads: L.append(lay(id,'line','transportation',cl(*k),{'line-color':col,'line-width':w(*st)},R,mn))
    L.append(lay('cyclable','line','transportation',['==',['get','subclass'],'cycleway'],{'line-color':c['cycle'],'line-width':w((11,.7),(14,1.6),(17,3.4)),'line-opacity':.85},R,11))
    L.append(lay('frontieres','line','boundary',['all',['==',['get','admin_level'],2],['!=',['get','maritime'],1]],{'line-color':c['rail'],'line-width':1.2,'line-dasharray':[3,2]}))
    L+= [lay('nom-eau','symbol','water_name',None,txt(c['wtext']),{'text-field':name,'text-font':['Noto Sans Italic'],'text-size':12},9),
     lay('nom-rue','symbol','transportation_name',cl('minor','service','tertiary','secondary','primary','trunk'),txt(c['soft']),{'text-field':name,'text-font':F(),'text-size':11,'symbol-placement':'line','symbol-spacing':420},14.5),
     lay('numero','symbol','transportation_name',['all',cl('primary','trunk','motorway','secondary'),['has','ref'],['<=',['get','ref_length'],6]],txt(c['soft'],1.8),{'text-field':['get','ref'],'text-font':F(True),'text-size':10,'symbol-placement':'line','symbol-spacing':600,'text-rotation-alignment':'viewport'},11),
     lay('sommet','symbol','mountain_peak',['has','ele'],txt(c['peak']),{'text-field':['concat','▲ ',['coalesce',name,''],'\n',['to-string',['get','ele']],' m'],'text-font':F(),'text-size':11,'text-max-width':8},11.5),
     lay('hameau','symbol','place',cl('hamlet','suburb','quarter','neighbourhood','isolated_dwelling'),txt(c['soft']),{'text-field':name,'text-font':F(),'text-size':11,'text-max-width':8},12.5),
     lay('village','symbol','place',cl('village'),txt(c['text']),{'text-field':name,'text-font':F(),'text-size':['interpolate',['linear'],['zoom'],10,11,15,15],'text-max-width':8},9.5),
     lay('ville','symbol','place',cl('town'),txt(c['text']),{'text-field':name,'text-font':F(True),'text-size':['interpolate',['linear'],['zoom'],7,11,14,18],'text-max-width':8},7),
     lay('cite','symbol','place',cl('city'),txt(c['text'],1.6),{'text-field':name,'text-font':F(True),'text-size':['interpolate',['linear'],['zoom'],4,11,12,22],'text-max-width':8},4)]
    return {'version':8,'name':n,'sources':{S:{'type':'vector','url':'https://tiles.openfreemap.org/planet'}},'sprite':'https://tiles.openfreemap.org/sprites/ofm_f384/ofm','glyphs':'https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf','layers':L}
nuit=dict(bg='#151D24',town='#1B252E',wood='#182C28',grass='#1B2F29',water='#17364B',build='#222E38',path='#5B6F63',rail='#35434F',minor='#2C3944',mid='#3B4A57',main='#50606E',moto='#6B5F45',case=None,cycle='#3C8C86',text='#E4E1D9',soft='#91A2AF',wtext='#6FA0BF',peak='#C9B27C',halo='#151D24')
jour=dict(bg='#F5F2EB',town='#ECE8DE',wood='#D3E3C6',grass='#E0EBD3',water='#B5D8EA',build='#E0DACD',path='#B09A78',rail='#CFC8BA',minor='#FFFFFF',mid='#FFFFFF',main='#FFE9B0',moto='#F9C978',case='#DDD6C7',cycle='#4FA99F',text='#26323B',soft='#6A7780',wtext='#4C87A6',peak='#7A6233',halo='#FBF9F4')
for n,c in (('nuit',nuit),('jour',jour)): json.dump(style('Ventoux '+n,c),open(f'assets/map/{n}.json','w'),ensure_ascii=False)
json.dump({'version':8,'sources':{'c':{'type':'raster','tileSize':256,'maxzoom':18,'tiles':[f'https://{s}.tile-cyclosm.openstreetmap.fr/cyclosm/{{z}}/{{x}}/{{y}}.png' for s in 'abc']}},'glyphs':'https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf','layers':[{'id':'c','type':'raster','source':'c'}]},open('assets/map/velo.json','w'))
