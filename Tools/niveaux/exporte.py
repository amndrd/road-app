# niveaux significatifs de chaque bâtiment -> texte pour l'outil Swift (Lambert 72, mètres)
import pickle,sys
k=int(sys.argv[1]);o=open(f"n{k}.txt","w");nb=0
for n,(g,lv) in pickle.load(open(f"s{k}.pkl","rb")).items():
    A=sum(l[0] for l in lv)
    if A<6:continue
    keep=[l for l in lv if l[0]>=max(15,.06*A)] or [max(lv,key=lambda l:l[0])]
    # les petits morceaux (lucarnes, cheminées, cages d'escalier) rejoignent le niveau le plus proche
    for l in lv:
        if not any(l is m for m in keep):min(keep,key=lambda m:abs(m[1]-l[1]))[2].extend(l[2])
    for a,h,fs in keep:
        rise=sum(f[0]*(f[2]-f[1]) for f in fs)/sum(f[0] for f in fs)
        o.write(f"L {n} {h:.1f} {rise:.1f}\n");nb+=1
        for f in fs:
            for i,r in enumerate(f[3]):o.write(("F " if i==0 else "H ")+" ".join(f"{x} {y}" for x,y in r)+"\n")
print(k,nb)
