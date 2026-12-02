<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Api\V1\ShareController;
use App\Http\Controllers\Controller;
use App\Models\Setting;
use App\Services\SearchIndex;
use App\Support\ApiException;

/** Admin → Settings → Search engines: what the sitemap holds, and a one-click "tell search engines now". */
class SeoController extends Controller
{
    public function show()
    {
        $this->authorizeIn('settings.manage');
        $e = SearchIndex::entries();
        $s = Setting::allValues();
        $key = SearchIndex::key();

        return $this->ok([
            'counts' => ['pages' => count($e['pages']), 'events' => count($e['events']), 'profiles' => count($e['members']), 'posts' => count($e['posts'])],
            'sitemap_url' => ShareController::SITE.'/sitemap.xml',
            'sitemaps' => [ShareController::SITE.'/sitemap-pages.xml', ShareController::SITE.'/sitemap-community.xml'],
            'indexnow_key_url' => ShareController::SITE."/$key.txt",
            'last_submitted_at' => $s['seo.indexnow_last'] ?? null,
            'last_submitted_count' => isset($s['seo.indexnow_count']) ? (int) $s['seo.indexnow_count'] : null,
            'search_console_url' => 'https://search.google.com/search-console/sitemaps?resource_id=sc-domain%3Aabvpconnect.org',
            'bing_url' => 'https://www.bing.com/webmasters/sitemaps',
        ]);
    }

    /** Send every public link to IndexNow search engines now (Bing, Yandex…). */
    public function submit()
    {
        $this->authorizeIn('settings.manage');
        $urls = SearchIndex::urls();
        if ($error = SearchIndex::submit($urls)) {
            throw new ApiException('INDEXNOW_FAILED', $error, 422);
        }

        return $this->ok(['submitted' => count($urls)] + $this->show()->getData(true)['data']);
    }
}
