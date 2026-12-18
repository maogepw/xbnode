<?php

declare(strict_types=1);

use Illuminate\Support\Facades\Route;
use Plugin\XbnodeRouting\Controllers\AdminController;

Route::prefix('api/v2/plugin/xbnode-routing')
    ->middleware(['admin'])
    ->group(function () {
        Route::post('validate', [AdminController::class, 'validatePolicy']);
        Route::get('preview/{nodeId}', [AdminController::class, 'previewNode'])
            ->whereNumber('nodeId');
    });
