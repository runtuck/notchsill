#!/bin/zsh
# Drives the test build: ./tools/uitest.sh start | <command...> | stop. Output lands in build/uitest/out.log.
cd "$(dirname "$0")/.."
LOG=build/uitest/out.log
case "$1" in
    start) rm -rf build/uitest/data; mkdir -p build/uitest/data
           NOTCHSILL_DATA_DIR=$PWD/build/uitest/data nohup "build/uitest/Notchsill Test.app/Contents/MacOS/NotchsillTest" > $LOG 2>&1 &
           sleep 1.5; cat $LOG ;;
    stop) pkill -x NotchsillTest; sleep 0.7 ;;
    *) n=$(wc -l < $LOG)
       osascript -l JavaScript -e "ObjC.import('Foundation'); \$.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately('notchsill.test', '$*', \$(), true)" >/dev/null
       sleep ${W:-0.5}; tail -n +$((n+1)) $LOG ;;
esac
