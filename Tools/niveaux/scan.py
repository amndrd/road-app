import sys,pickle,collections;from gp import *
k=int(sys.argv[1]);K=4;c=db();G={};R=collections.defaultdict(list)
def ar(r):
    o=r[0];return sum((r[i][0]-o[0])*(r[(i+1)%len(r)][1]-o[1])-(r[(i+1)%len(r)][0]-o[0])*(r[i][1]-o[1]) for i in range(len(r)))/2
for s,t,g in c.execute("select BUSOLID_ID,TYPE,geom from BuildingFaces where TYPE in('ROOFSURFACE','GROUNDSURFACE') and ENDLIFE is null"):
    n=int(s.rsplit("/",1)[1])
    if n%K!=k:continue
    for r in geom(g):
        if t[0]=="G":z=min(p[2] for p in r[0]);G[n]=min(z,G.get(n,1e9))
        else:
            a=abs(ar(r[0]))-sum(abs(ar(h)) for h in r[1:])
            if a>.5:
                z=[p[2] for p in r[0]];R[n].append((a,min(z),max(z),[[(round(p[0],2),round(p[1],2)) for p in q[:-1]] for q in r]))
out={}
for n,fs in R.items():
    g=G.get(n,min(f[1] for f in fs));fs=sorted(((a,lo-g,hi-g,r) for a,lo,hi,r in fs),key=lambda f:f[1]+f[2])
    lv=[]
    for f in fs:
        h=(f[1]+f[2])/2
        if lv and h-lv[-1][1]<2:
            L=lv[-1];L[1]=(L[1]*L[0]+h*f[0])/(L[0]+f[0]);L[0]+=f[0];L[2].append(f)
        else:lv.append([f[0],h,[f]])
    out[n]=(g,lv)
pickle.dump(out,open(f"s{k}.pkl","wb"),-1);print(k,len(out))
