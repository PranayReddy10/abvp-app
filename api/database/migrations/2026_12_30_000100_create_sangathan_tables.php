<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Sangathan: the organisation's office bearers (dayitva) at every level, by term.
 * Kept apart from "responsibilities" so nothing here shows on member profiles.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('sangathan_posts', function (Blueprint $t) {
            $t->id();
            $t->string('level', 20)->index(); // national | state | vibhag | district | unit
            $t->string('name', 80);
            $t->string('name_hi', 80)->nullable();
            $t->unsignedSmallInteger('rank')->default(100);
            $t->timestamps();
        });
        Schema::create('sangathan_teams', function (Blueprint $t) {
            $t->id();
            $t->string('name', 80);
            $t->string('name_hi', 80)->nullable();
            $t->unsignedSmallInteger('rank')->default(100);
            $t->timestamps();
        });
        Schema::create('sangathan_members', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->foreignId('org_unit_id')->constrained('org_units')->cascadeOnDelete();
            $t->foreignId('post_id')->nullable()->constrained('sangathan_posts')->cascadeOnDelete();
            $t->foreignId('team_id')->nullable()->constrained('sangathan_teams')->cascadeOnDelete();
            $t->string('team_role', 10)->nullable(); // head | member
            $t->string('term', 12)->index();
            $t->foreignId('added_by')->nullable()->constrained('users')->nullOnDelete();
            $t->timestamps();
            $t->index(['org_unit_id', 'term']);
            $t->index(['user_id', 'term']);
        });

        $now = now();
        $posts = [
            'national' => [['Rashtriya Adhyaksh', 'राष्ट्रीय अध्यक्ष'], ['Rashtriya Mahamantri', 'राष्ट्रीय महामंत्री'], ['Rashtriya Sangathan Mantri', 'राष्ट्रीय संगठन मंत्री'], ['Rashtriya Upadhyaksh', 'राष्ट्रीय उपाध्यक्ष'], ['Rashtriya Mantri', 'राष्ट्रीय मंत्री'], ['NEC Member', 'राष्ट्रीय कार्यकारिणी सदस्य'], ['CWC Member', 'केंद्रीय कार्यसमिति सदस्य']],
            'state' => [['Prant Adhyaksh', 'प्रांत अध्यक्ष'], ['Prant Upadhyaksh', 'प्रांत उपाध्यक्ष'], ['Prant Mantri', 'प्रांत मंत्री'], ['Prant Sangathan Mantri', 'प्रांत संगठन मंत्री'], ['Prant Sah Mantri', 'प्रांत सह मंत्री'], ['Prant Karyalay Mantri', 'प्रांत कार्यालय मंत्री'], ['Prant Chhatra Pramukh', 'प्रांत छात्रा प्रमुख'], ['Prant Karyakarini Sadasya (SEC)', 'प्रांत कार्यकारिणी सदस्य'], ['Prant Karyasamiti Sadasya (SWC)', 'प्रांत कार्यसमिति सदस्य']],
            'vibhag' => [['Vibhag Sanyojak', 'विभाग संयोजक'], ['Vibhag Sangathan Mantri', 'विभाग संगठन मंत्री'], ['Vibhag Chhatra Pramukh', 'विभाग छात्रा प्रमुख']],
            'district' => [['Jila Sanyojak', 'जिला संयोजक'], ['Jila Sangathan Mantri', 'जिला संगठन मंत्री'], ['Jila Chhatra Pramukh', 'जिला छात्रा प्रमुख'], ['Nagar Mantri', 'नगर मंत्री'], ['Nagar Sah Mantri', 'नगर सह मंत्री']],
            'unit' => [['Ikai Adhyaksh', 'इकाई अध्यक्ष'], ['Ikai Mantri', 'इकाई मंत्री'], ['Ikai Sah Mantri', 'इकाई सह मंत्री']],
        ];
        foreach ($posts as $level => $list) {
            foreach ($list as $i => [$en, $hi]) {
                DB::table('sangathan_posts')->insert(['level' => $level, 'name' => $en, 'name_hi' => $hi, 'rank' => ($i + 1) * 10, 'created_at' => $now, 'updated_at' => $now]);
            }
        }
        foreach ([['Social Media', 'सोशल मीडिया'], ['Media', 'मीडिया'], ['Karyalay (Office)', 'कार्यालय'], ['SFD', 'एसएफडी'], ['Think India', 'थिंक इंडिया'], ['Rashtriya Kala Manch', 'राष्ट्रीय कला मंच'], ['Medivision', 'मेडिविज़न']] as $i => [$en, $hi]) {
            DB::table('sangathan_teams')->insert(['name' => $en, 'name_hi' => $hi, 'rank' => ($i + 1) * 10, 'created_at' => $now, 'updated_at' => $now]);
        }
    }

    public function down(): void
    {
        Schema::dropIfExists('sangathan_members');
        Schema::dropIfExists('sangathan_teams');
        Schema::dropIfExists('sangathan_posts');
    }
};
