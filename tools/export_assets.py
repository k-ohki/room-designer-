#!/usr/bin/env python3
"""web/index.html のモデルを visionOS 用の素材に書き出す。

    pip install usd-core playwright && playwright install chromium
    python3 tools/export_assets.py            # visionos/RoomDesigner/Resources/ を作り直す

出力: catalog.json / <id>.usdz(ペットは動きつき) / thumb_<id>.png / floors_N.jpg / walls_N.jpg / ceilings_N.jpg / edge.png
オプション: --chrome 実行ファイル, --three three.min.js(CDNが使えない環境用)
"""
import argparse, base64, json, os, shutil, tempfile
from pathlib import Path
from playwright.sync_api import sync_playwright
from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, UsdUtils

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "visionos/RoomDesigner/Resources"
FPS, FRAMES = 24, 503  # 動きは t=0..20π(約21秒)。全しぐさの周期が割り切れ、つなぎ目なくループする

HOOK = r"""
  window.__export=()=>{
    const px=t=>t.image.width>1024?t.image.toDataURL("image/jpeg",.88):t.image.toDataURL("image/jpeg",.92);
    const surfaces=l=>l.map(f=>{ const t=f.tex(); return {name:f.n,width:t.meters[0],height:t.meters[1],img:px(t)}; });
    // すみの陰(AO)は、黒の濃さだけを持つ透明画像にして重ねる
    const edge=(()=>{ const c=document.createElement("canvas"); c.width=c.height=512; const g=c.getContext("2d"); g.drawImage(ao.image,0,0);
      const d=g.getImageData(0,0,512,512); for(let i=0;i<d.data.length;i+=4){ const v=d.data[i]; d.data.set([60,40,32,(255-v)*.75],i); }
      g.putImageData(d,0,0); return c.toDataURL(); })();
    const model=(id,g,wall)=>{
      const all=[]; g.traverse(o=>all.push(o));
      const anim=!wall&&g.userData.anim, at=i=>{ if(anim) anim(i/__FRAMES__*Math.PI*20); g.updateMatrixWorld(true); };
      const seen=all.map(()=>new Set()); // 動く部品だけを独立ノードにし、ほかは素材ごとに結合する
      for(let i=0;i<40;i++){ at(i*7.3); all.forEach((o,k)=>{ o.updateMatrix(); seen[k].add(o.matrix.elements.map(v=>v.toFixed(5)).join()); }); }
      if(id==="clock") all.filter(o=>o.type==="Group"&&o.children.length===1&&o.children[0].isMesh).forEach((o,i)=>{ o.rotation.set(0,0,0); o.name=["hourHand","minuteHand"][i]; });
      const rigid=all.filter((o,k)=>o===g||seen[k].size>1||o.name), up=o=>{ while(!rigid.includes(o)) o=o.parent; return o; };
      at(0);
      const mats=[], nodes=rigid.map((o,i)=>({name:o.name||"part"+i,parent:o===g?-1:rigid.indexOf(up(o.parent)),xf:[],meshes:{}}));
      all.filter(o=>o.isMesh).forEach(o=>{
        const r=up(o), M4=r.matrixWorld.clone().invert().multiply(o.matrixWorld), N=new THREE.Matrix3().getNormalMatrix(M4), m=o.material;
        let k=mats.indexOf(m); if(k<0) k=mats.push(m)-1;
        const geo=nodes[rigid.indexOf(r)].meshes, e=geo[k]=geo[k]||{p:[],n:[],i:[]}, a=o.geometry.attributes, v=new THREE.Vector3();
        const idx=o.geometry.index?[...o.geometry.index.array]:[...Array(a.position.count).keys()];
        for(const s of m.side===2?[1,-1]:[1]){ // 両面素材は裏面も作る
          const base=e.p.length/3;
          for(let i=0;i<a.position.count;i++){
            v.fromBufferAttribute(a.position,i).applyMatrix4(M4); e.p.push(...v.toArray().map(x=>+x.toFixed(5)));
            v.fromBufferAttribute(a.normal,i).applyMatrix3(N).normalize().multiplyScalar(s); e.n.push(...v.toArray().map(x=>+x.toFixed(3))); }
          for(let i=0;i<idx.length;i+=3){ const [x,y,z]=[idx[i],idx[i+1],idx[i+2]].map(q=>q+base); e.i.push(x,s>0?y:z,s>0?z:y); } } });
      const p=new THREE.Vector3(), q=new THREE.Quaternion(), s=new THREE.Vector3();
      for(let i=0;i<=(rigid.some((o,k)=>o!==g&&!o.name)?__FRAMES__:0);i++){ at(i);
        rigid.forEach((o,k)=>{ const P=nodes[k].parent<0?new THREE.Matrix4():rigid[nodes[k].parent].matrixWorld.clone().invert();
          P.multiply(o.matrixWorld).decompose(p,q,s); nodes[k].xf.push([p.toArray(),q.toArray(),s.toArray()]); }); }
      return {id,nodes,mats:mats.map(m=>({c:m.color.toArray(),e:m.emissive.toArray().map(x=>x*m.emissiveIntensity),r:m.roughness,m:m.metalness,o:m.opacity}))};
    };
    const kinds=[["furniture",FURNITURE],["pet",PETS],["wall",WALLDECO]], items=[], models=[], thumbs={};
    for(const [kind,list] of kinds) for(const f of list){ const g=make(f);
      items.push({id:f.id,name:f.n,kind,width:f.w||1,depth:f.d||1,isRug:!!f.rug,wallHeight:g.userData.wy||0});
      models.push(model(f.id,g,kind==="wall")); thumbs[f.id]=f.el.querySelector("img").src; }
    return {catalog:{items,walls:surfaces(WALLPAPERS),floors:surfaces(FLOORS),ceilings:surfaces(CEILINGS),sizes:SIZES.map(z=>({meters:z.m,name:z.n}))},models,thumbs,edge};
  };
""".replace("__FRAMES__", str(FRAMES))


def grab(chrome, three):
    html = (ROOT / "web/index.html").read_text(encoding="utf-8")
    mark = "  resize(); updateCamera(); renderer.setAnimationLoop(loop);"
    assert mark in html and "setSize(74,60" in html, "web/index.html の構造が変わったので HOOK の差しこみ位置を直す"
    html = html.replace(mark, HOOK).replace("setSize(74,60", "setSize(148,120")
    with sync_playwright() as p:
        b = p.chromium.launch(executable_path=chrome, args=["--no-sandbox", "--enable-unsafe-swiftshader"])
        pg = b.new_page(device_scale_factor=2)
        pg.on("pageerror", lambda e: print("page error:", e))
        pg.route("http://room.test/", lambda r: r.fulfill(body=html, content_type="text/html;charset=utf-8"))
        if three:
            pg.route("**/three.min.js", lambda r: r.fulfill(path=three, content_type="text/javascript"))
        pg.goto("http://room.test/", wait_until="domcontentloaded")
        data = pg.evaluate("__export()")
        b.close()
    return data


def write_usdz(m, path):
    with tempfile.TemporaryDirectory() as d:
        usd = f"{d}/{m['id']}.usdc"
        st = Usd.Stage.CreateNew(usd)
        UsdGeom.SetStageUpAxis(st, UsdGeom.Tokens.y)
        UsdGeom.SetStageMetersPerUnit(st, 1)
        root = UsdGeom.Xform.Define(st, "/" + m["id"])
        st.SetDefaultPrim(root.GetPrim())
        mats = []
        for i, a in enumerate(m["mats"]):
            mat = UsdShade.Material.Define(st, f"/{m['id']}/Materials/m{i}")
            s = UsdShade.Shader.Define(st, f"{mat.GetPath()}/surface")
            s.CreateIdAttr("UsdPreviewSurface")
            C, F = Sdf.ValueTypeNames.Color3f, Sdf.ValueTypeNames.Float
            for n, t, v in (("diffuseColor", C, Gf.Vec3f(*a["c"])), ("emissiveColor", C, Gf.Vec3f(*a["e"])),
                            ("roughness", F, a["r"]), ("metallic", F, a["m"]), ("opacity", F, a["o"])):
                s.CreateInput(n, t).Set(v)
            mat.CreateSurfaceOutput().ConnectToSource(s.ConnectableAPI(), "surface")
            mats.append(mat)
        paths = []
        for n in m["nodes"]:
            top = n["parent"] < 0
            pth = f"/{m['id']}" if top else f"{paths[n['parent']]}/{n['name']}"
            paths.append(pth)
            if not top:
                x = UsdGeom.Xform.Define(st, pth)
                ops = [x.AddTranslateOp(), x.AddOrientOp(), x.AddScaleOp()]
                last = None
                for f, (p, q, s) in enumerate(n["xf"]):
                    q = Gf.Quatf(q[3], *q[:3])
                    if last is not None and Gf.Dot(last, q) < 0:
                        q = -q
                    last = q
                    for op, v in zip(ops, (Gf.Vec3d(*p), q, Gf.Vec3f(*s))):
                        op.Set(v, f) if len(n["xf"]) > 1 else op.Set(v)
            for k, g in n["meshes"].items():
                me = UsdGeom.Mesh.Define(st, f"{pth}/mesh{k}")
                pts = [Gf.Vec3f(*g["p"][i:i + 3]) for i in range(0, len(g["p"]), 3)]
                me.CreatePointsAttr(pts)
                me.CreateNormalsAttr([Gf.Vec3f(*g["n"][i:i + 3]) for i in range(0, len(g["n"]), 3)])
                me.SetNormalsInterpolation("vertex")
                me.CreateFaceVertexIndicesAttr(g["i"])
                me.CreateFaceVertexCountsAttr([3] * (len(g["i"]) // 3))
                me.CreateSubdivisionSchemeAttr("none")
                me.CreateExtentAttr(UsdGeom.PointBased.ComputeExtent(pts))
                UsdShade.MaterialBindingAPI.Apply(me.GetPrim()).Bind(mats[int(k)])
        if any(len(n["xf"]) > 1 for n in m["nodes"]):
            st.SetTimeCodesPerSecond(FPS); st.SetFramesPerSecond(FPS)
            st.SetStartTimeCode(0); st.SetEndTimeCode(FRAMES)
        st.Save()
        assert UsdUtils.CreateNewUsdzPackage(usd, str(path))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--chrome"); ap.add_argument("--three")
    a = ap.parse_args()
    d = grab(a.chrome, a.three)
    shutil.rmtree(OUT, ignore_errors=True); OUT.mkdir(parents=True)
    raw = lambda u: base64.b64decode(u.split(",")[1])
    for kind in ("walls", "floors", "ceilings"):
        for i, s in enumerate(d["catalog"][kind]): (OUT / f"{kind}_{i}.jpg").write_bytes(raw(s.pop("img")))
    (OUT / "edge.png").write_bytes(raw(d["edge"]))
    (OUT / "catalog.json").write_text(json.dumps(d["catalog"], ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    for k, u in d["thumbs"].items(): (OUT / f"thumb_{k}.png").write_bytes(raw(u))
    for m in d["models"]:
        write_usdz(m, OUT / f"{m['id']}.usdz")
        print(m["id"], len(m["nodes"]), "nodes", sum(len(g["i"]) // 3 for n in m["nodes"] for g in n["meshes"].values()), "tris")


if __name__ == "__main__":
    main()
