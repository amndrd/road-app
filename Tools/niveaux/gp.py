import os,sqlite3,struct
P=os.environ["URBIS"]  # UrbISBuildings3D_04000.gpkg
def geom(b):
    fl=b[3];i=8+{0:0,1:32,2:48,3:48,4:64}[(fl>>1)&7];out=[]
    def g(i):
        o="<" if b[i] else ">";t=struct.unpack_from(o+"I",b,i+1)[0];i+=5
        z=t>1000 or t&0x80000000;k=t%1000 if t<0x80000000 else t&0xff;d=3 if z else 2
        n=struct.unpack_from(o+"I",b,i)[0];i+=4
        if k==3:
            rs=[]
            for _ in range(n):
                m=struct.unpack_from(o+"I",b,i)[0];i+=4;v=struct.unpack_from(o+f"{m*d}d",b,i);i+=8*m*d
                rs.append([v[j:j+d] for j in range(0,m*d,d)])
            out.append(rs)
        else:
            for _ in range(n):i=g(i)
        return i
    g(i);return out
def db():return sqlite3.connect("file:"+P+"?mode=ro",uri=True)
