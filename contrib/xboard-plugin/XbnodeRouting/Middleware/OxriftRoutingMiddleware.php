<?php

declare(strict_types=1);

namespace Plugin\XbnodeRouting\Middleware;

use App\Models\Server;
use Closure;
use Illuminate\Http\Request;
use InvalidArgumentException;
use Plugin\XbnodeRouting\Services\PolicyResolver;
use Symfony\Component\HttpFoundation\Response;

class XbnodeRoutingMiddleware
{
    private const FORMAT_XRAY = 'xray';
    private const FORMAT_XBNODE = 'xbnode-v1';
    private const GEODATA_XBNODE = 'xbnode-v2';

    public function __construct(private readonly PolicyResolver $resolver)
    {
    }

    public function handle(Request $request, Closure $next): Response
    {
        if (!$this->isNodeConfigRequest($request) || !$request->exists('routing_format')) {
            return $next($request);
        }

        $format = (string) $request->input('routing_format', self::FORMAT_XRAY);
        if (!in_array($format, [self::FORMAT_XRAY, self::FORMAT_XBNODE], true)) {
            return response()->json(['message' => 'Supported routing formats: xray, xbnode-v1.'], 400);
        }

        if ($format !== self::FORMAT_XBNODE) {
            return $next($request);
        }

        $includeDns = $request->input('dns_format') === self::FORMAT_XBNODE;
        if ($request->exists('dns_format') && !$includeDns) {
            return response()->json(['message' => 'Supported DNS format: xbnode-v1.'], 400);
        }

        $includeGeodata = !$request->exists('geodata_format')
            || $request->input('geodata_format') === self::GEODATA_XBNODE;

        // Preserve client's ETag and strip If-None-Match so the controller always returns
        // the full base payload; we recompute ETag after injecting xbnode_routing.
        $clientIfNoneMatch = (string) $request->header('If-None-Match', '');
        if ($clientIfNoneMatch !== '') {
            $request->headers->remove('If-None-Match');
        }

        /** @var Response $response */
        $response = $next($request);
        if ($response->getStatusCode() !== 200) {
            return $response;
        }

        $rawContent = $response->getContent();
        if (!is_string($rawContent) || $rawContent === '') {
            return $response;
        }

        $payload = json_decode($rawContent, true);
        if (!is_array($payload)) {
            return $response;
        }

        /** @var Server|null $node */
        $node = $request->attributes->get('node_info');
        $panelRoutes = isset($payload['routes']) && is_array($payload['routes']) ? $payload['routes'] : null;

        try {
            $resolved = $this->resolver->resolveForNode($node, $includeDns, $includeGeodata, $panelRoutes);
        } catch (InvalidArgumentException $error) {
            return response()->json(['message' => $error->getMessage()], 409);
        }

        if ($resolved['strip_legacy_fields']) {
            unset(
                $payload['routes'],
                $payload['custom_routes'],
                $payload['custom_outbounds'],
                $payload['custom_route_rules']
            );
        }

        if ($resolved['policy'] !== null) {
            $payload['xbnode_routing'] = $resolved['policy'];
        }

        $encoded = json_encode($payload, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
        if ($encoded === false) {
            return response()->json(['message' => 'Failed to encode xbnode_routing response.'], 500);
        }

        $eTag = sha1($encoded);
        $quotedETag = "\"{$eTag}\"";

        if ($clientIfNoneMatch !== '' && (str_contains($clientIfNoneMatch, $eTag) || trim($clientIfNoneMatch) === $quotedETag)) {
            return response('', 304)->header('ETag', $quotedETag);
        }

        return response($encoded, 200, ['Content-Type' => 'application/json'])
            ->header('ETag', $quotedETag);
    }

    private function isNodeConfigRequest(Request $request): bool
    {
        if (!$request->isMethod('GET')) {
            return false;
        }
        $path = trim($request->path(), '/');
        return $path === 'api/v2/server/config' || $path === 'api/v1/server/UniProxy/config';
    }
}
