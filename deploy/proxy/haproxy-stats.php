<?php
$query = rawurldecode($_SERVER['QUERY_STRING'] ?? '');
$query = preg_replace('/[^a-zA-Z0-9;?=._-]/', '', $query);
if ($query !== '' && $query[0] !== ';') {
    $query = '?' . $query;
}
$context = stream_context_create([
    'http' => ['follow_location' => 0, 'timeout' => 3],
]);
$body = @file_get_contents('http://127.0.0.1:41398/stats' . $query, false, $context);
if ($body === false) {
    http_response_code(502);
    exit('HAProxy stats unavailable');
}

header('Cache-Control: no-store');
foreach ($http_response_header ?? [] as $header) {
    if (stripos($header, 'Content-Type:') === 0 || preg_match('/\ARefresh: *[0-9]+\z/i', $header)) {
        header($header);
    }
}

echo str_replace('href="/stats', 'href="?', $body);
