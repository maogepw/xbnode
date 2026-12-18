<?php

declare(strict_types=1);

namespace Plugin\XbnodeRouting\Controllers;

use App\Http\Controllers\Controller;
use App\Models\Server;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use InvalidArgumentException;
use Plugin\XbnodeRouting\Services\XbnodeRoutingPolicy;
use Plugin\XbnodeRouting\Services\PolicyResolver;

class AdminController extends Controller
{
    public function __construct(private readonly PolicyResolver $resolver)
    {
    }

    /**
     * Validate a raw Xbnode YAML or JSON policy and return structured diagnostics.
     */
    public function validatePolicy(Request $request): JsonResponse
    {
        $yaml = $request->input('yaml');
        if (!is_string($yaml) || trim($yaml) === '') {
            return response()->json([
                'valid' => false,
                'issues' => [[
                    'path' => ['yaml'],
                    'message' => '请提供待校验的 Xbnode YAML 策略内容。',
                    'severity' => 'error',
                ]],
            ], 422);
        }

        try {
            $parsed = XbnodeRoutingPolicy::parse($yaml);
        } catch (InvalidArgumentException $error) {
            return response()->json([
                'valid' => false,
                'issues' => [[
                    'path' => ['yaml'],
                    'message' => $error->getMessage(),
                    'severity' => 'error',
                ]],
            ], 422);
        }

        $issues = XbnodeRoutingPolicy::diagnostics($parsed);
        $hasErrors = array_filter($issues, static fn (array $item): bool => $item['severity'] === 'error') !== [];

        return response()->json([
            'valid' => !$hasErrors,
            'issues' => $issues,
            'normalized' => $parsed,
        ], $hasErrors ? 422 : 200);
    }

    /**
     * Preview the final composed xbnode_routing JSON for a specific Xboard node ID.
     */
    public function previewNode(int $nodeId): JsonResponse
    {
        $node = Server::query()->find($nodeId);
        if (!$node) {
            return response()->json(['message' => "Node #{$nodeId} not found."], 404);
        }

        try {
            $resolved = $this->resolver->resolveForNode($node, true, true);
        } catch (InvalidArgumentException $error) {
            return response()->json(['message' => $error->getMessage()], 409);
        }

        return response()->json([
            'node_id' => $node->id,
            'node_name' => $node->name,
            'matched_sources' => $resolved['matched_sources'],
            'xbnode_routing' => $resolved['policy'],
        ]);
    }
}
