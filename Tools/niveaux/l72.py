import math
# WGS84 -> Lambert belge 72 (EPSG:31370)
A,F=6378388.0,1/297.0;E2=2*F-F*F;E=math.sqrt(E2)
def _m(p):return math.cos(p)/math.sqrt(1-E2*math.sin(p)**2)
def _t(p):return math.tan(math.pi/4-p/2)/((1-E*math.sin(p))/(1+E*math.sin(p)))**(E/2)
P1,P2,L0=map(math.radians,(51.16666723333333,49.8333339,4.367486666666666))
N=(math.log(_m(P1))-math.log(_m(P2)))/(math.log(_t(P1))-math.log(_t(P2)));G=_m(P1)/(N*_t(P1)**N)
T=(-106.8686,52.2978,-103.7239);R=[math.radians(s/3600) for s in(0.3366,-0.457,1.8422)];S=1-1.2747e-6
def fwd(lat,lon):
    a=6378137.0;e2=2/298.257223563-(1/298.257223563)**2;p,l=math.radians(lat),math.radians(lon);n=a/math.sqrt(1-e2*math.sin(p)**2)
    X,Y,Z=(n*math.cos(p)*math.cos(l)-T[0])/S,(n*math.cos(p)*math.sin(l)-T[1])/S,(n*(1-e2)*math.sin(p)-T[2])/S
    x=X+R[2]*Y-R[1]*Z;y=-R[2]*X+Y+R[0]*Z;z=R[1]*X-R[0]*Y+Z
    l=math.atan2(y,x);d=math.hypot(x,y);p=math.atan2(z,d*(1-E2))
    for _ in range(6):n=A/math.sqrt(1-E2*math.sin(p)**2);p=math.atan2(z+E2*n*math.sin(p),d)
    r=A*G*_t(p)**N;th=N*(l-L0);return 150000.013+r*math.sin(th),5400088.438-r*math.cos(th)
def inv(x,y):
    lat,lon=50.85+(y-170000)/111200,4.36+(x-149500)/70300
    for _ in range(6):
        a,b=fwd(lat,lon);lat+=(y-b)/111230;lon+=(x-a)/(111320*math.cos(math.radians(lat)))
    return lat,lon
