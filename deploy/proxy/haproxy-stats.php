<?php
$method = $_SERVER['REQUEST_METHOD'];
if ($method !== 'GET' && $method !== 'HEAD') {
    header('Allow: GET, HEAD');
    http_response_code(405);
    exit;
}

$query = rawurldecode($_SERVER['QUERY_STRING'] ?? '');
if (!preg_match('/\A((?:;(?:up|norefresh|csv|json(?:-schema)?))*)(?:\??scope=([A-Za-z0-9._-]{0,20}))?\z/', $query, $view)) {
    http_response_code(400);
    exit;
}

$url = 'http://127.0.0.1:41398/stats' . $view[1];
if (isset($view[2])) {
    $url .= '?scope=' . $view[2];
}
$context = stream_context_create([
    'http' => ['method' => $method, 'follow_location' => 0, 'timeout' => 3],
]);
$body = @file_get_contents($url, false, $context);
$headers = $http_response_header ?? [];
if ($body === false || !preg_match('/\AHTTP\/\S+ 200(?: |\z)/', $headers[0] ?? '')) {
    http_response_code(502);
    exit('HAProxy stats unavailable');
}

header('Cache-Control: no-store');
$isHtml = false;
foreach ($headers as $header) {
    if (stripos($header, 'Content-Type:') === 0) {
        header($header);
        $isHtml = stripos($header, 'text/html') !== false;
    } elseif (preg_match('/\ARefresh: *[0-9]+\z/i', $header)) {
        header($header);
    }
}

if ($method === 'GET') {
    echo $isHtml ? str_replace('href="/stats', 'href="?', $body) : $body;
}
