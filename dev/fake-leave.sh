#!/bin/sh
# the end of the session, stood in for (Services/Leaving, SHANI_LEAVE_COMMAND):
# writes down what was asked and leaves the harness's session running
echo "$1" >> /tmp/shani-left
