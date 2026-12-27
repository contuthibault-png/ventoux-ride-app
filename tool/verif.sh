mkdir -p /tmp/bt/out /tmp/bt/profils /tmp/bt/zones; cp assets/profiles/* /tmp/bt/profils/
curl -sS https://brouter.de/brouter/segments4/E5_N40.rd5 -o /tmp/bt/zones/E5_N40.rd5; ls -la /tmp/bt/zones > /tmp/out/moteur.txt
javac -nowarn -d /tmp/bt/out $(find android/app/src/main/java/btools -name '*.java') tool/Essai.java 2>&1 | tail -5 >> /tmp/out/moteur.txt
java -Xmx256m -cp /tmp/bt/out Essai >> /tmp/out/moteur.txt 2>&1
docker run --rm -v $PWD:/p -v /tmp/out:/tmp/out ubuntu:24.04 bash -c 'export DEBIAN_FRONTEND=noninteractive; apt-get update -qq; apt-get install -y -qq curl ca-certificates xz-utils xvfb xauth libgl1 libegl1 libgles2 libopengl0 libglx-mesa0 libgl1-mesa-dri libuv1t64 libjpeg-turbo8 libpng16-16t64 libcurl4t64 libicu74 libwebp7 > /dev/null 2>&1
curl -sS https://nodejs.org/dist/v22.14.0/node-v22.14.0-linux-x64.tar.xz | tar xJ -C /usr/local --strip-components=1
mkdir -p /ml && cd /ml && npm init -y > /dev/null && npm i --silent @maplibre/maplibre-gl-native sharp; cp /p/tool/rendu.js .
for s in jour nuit; do timeout 200 xvfb-run -a node rendu.js /p/assets/map/$s.json $s; done' > /tmp/out/carte.txt 2>&1
