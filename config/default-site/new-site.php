<?php
// Sample page of a new website. Replace it with your own files.
mysqli_report(MYSQLI_REPORT_OFF);
$db = @mysqli_connect(getenv('MYSQL_HOST'), getenv('MYSQL_USER'), getenv('MYSQL_PASSWORD'), getenv('MYSQL_DATABASE'));
$name = htmlspecialchars($_SERVER['SERVER_NAME']);
?>
<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title><?= $name ?></title>
<body style="font:18px/1.6 system-ui,sans-serif;max-width:34rem;margin:15vh auto;padding:0 1rem">
<h1><?= $name ?> is ready</h1>
<p>Database: <?= $db ? 'connected' : 'not connected' ?></p>
<p>Put your website's files in its folder to replace this page.</p>
