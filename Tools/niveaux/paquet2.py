import pickle,collections,lzma,struct
T=collections.defaultdict(list)
for k in range(4):
    for c,v in pickle.load(open(f"p{k}.pkl","rb")).items():T[c]+=v
def zz(n):
    n=(n<<1) if n>=0 else (-n<<1)-1;b=bytearray()
    while n>127:b.append(n&127|128);n>>=7
    b.append(n);return b
idx=b"";data=b"";
for (a,b),ls in sorted(T.items()):
    ls.sort(key=lambda l:(l[2][0][0][0]//700,l[2][0][0][1]));o=bytearray(zz(len(ls)));px,py=a*8000,b*5000
    for h,r,rs in ls:
        o+=zz(round(h*2))+zz(round(r*2))+zz(len(rs))
        for q in rs:
            o+=zz(len(q))
            for x,y in q:o+=zz(x-px)+zz(y-py);px,py=x,y
    c=lzma.compress(bytes(o),preset=6)
    idx+=struct.pack("<iiIII",a,b,len(data),len(c),len(o));data+=c
open("bruxelles.niveaux","wb").write(struct.pack("<I",len(T))+idx+data);print(len(T),"cases",(len(idx)+len(data))/1e6,"Mo")
