<?php
// Container healthcheck target. Copied into the image and aliased to /healthz.php.
header('Content-Type: text/plain');
header('Cache-Control: no-store');
echo "ok\n";
