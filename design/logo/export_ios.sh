# Exports the iOS app icons from d_cartstar.svg.
# iOS icons must be opaque, and Edge screenshots are RGB with no alpha
# channel, so each size is a headless Edge screenshot of the SVG.
EDGE="/c/Program Files (x86)/Microsoft/Edge/Application/msedge.exe"
DIR=../../ios/Runner/Assets.xcassets/AppIcon.appiconset
mkdir -p out/ios
python -c "
import json
d = json.load(open('$DIR/Contents.json'))
for f, s in sorted({(i['filename'], round(float(i['size'].split('x')[0]) * int(i['scale'][0])))
                    for i in d['images'] if 'filename' in i}):
    print(f, s)" | tr -d '\r' > out/ios/sizes.txt
while read -r f s; do
  "$EDGE" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
    --window-size="$s,$s" --screenshot="$(cygpath -w "$PWD")\\out\\ios\\$s.png" \
    "file:///$(cygpath -m "$PWD")/shot.html?f=d_cartstar.svg&s=$s" </dev/null >/dev/null 2>&1
  cp "out/ios/$s.png" "$DIR/$f"
  python -c "import struct,sys; d=open(sys.argv[1],'rb').read(); w,h=struct.unpack('>II',d[16:24]); print(sys.argv[2], w, h, 'opaque' if d[25]==2 else 'HAS ALPHA')" "$DIR/$f" "$f"
done < out/ios/sizes.txt
rm -rf out/ios
