EDGE="/c/Program Files (x86)/Microsoft/Edge/Application/msedge.exe"
R=../../android/app/src/main/res
ras(){ "$EDGE" --headless=new --disable-gpu --allow-file-access-from-files --virtual-time-budget=3000 --dump-dom "file:///$(cygpath -m $PWD)/raster.html?f=$1&s=$2" 2>/dev/null | grep -o 'PNG:data:image/png;base64,[^<]*' | sed 's/^PNG:data:image\/png;base64,//' | base64 -d > "$3"; echo "$3 $(python -c "import struct,sys;d=open(sys.argv[1],'rb').read();print(struct.unpack('>II',d[16:24]))" "$3")"; }
for p in mdpi:48:108 hdpi:72:162 xhdpi:96:216 xxhdpi:144:324 xxxhdpi:192:432; do
  IFS=: read d l f <<< "$p"
  ras d_cartstar.svg $l $R/mipmap-$d/ic_launcher.png
  ras d_foreground.svg $f $R/mipmap-$d/ic_launcher_foreground.png
done
ras d_cartstar.svg 192 ../../web/icons/Icon-192.png
ras d_cartstar.svg 512 ../../web/icons/Icon-512.png
ras d_maskable.svg 192 ../../web/icons/Icon-maskable-192.png
ras d_maskable.svg 512 ../../web/icons/Icon-maskable-512.png
[ -f ../../web/favicon.png ] && ras d_cartstar.svg 32 ../../web/favicon.png
mkdir -p out && ras d_cartstar.svg 512 out/play-store-icon-512.png
