<?php
header('Refresh: 2');
if (@readfile('http://127.0.0.1:41398/stats') === false) {
    http_response_code(502);
}
