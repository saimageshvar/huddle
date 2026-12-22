#!/bin/sh
# Lists the labs in App/Features: each file holds one LabFeature named after the file.
echo "let labFeatures: [any LabFeature] = ["
for f in App/Features/*.swift; do [ -e "$f" ] && echo "    $(basename "$f" .swift)(),"; done
echo "]"
