package com.emirhansoylu.kuranmeal.widgets

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import com.emirhansoylu.kuranmeal.R

/**
 * Günün ayeti aracı.
 *
 * Gösterilen metin uygulamanın yazdığı veriden gelir; araç kendi başına
 * veritabanına erişemez. Bu yüzden iki durum ayrı ele alınır:
 *
 *  - Veri bugüne aitse doğrudan gösterilir.
 *  - Veri bayatsa (kullanıcı uygulamayı günlerdir açmamışsa) yanlış bir
 *    "günün ayeti" göstermek yerine kullanıcıdan uygulamayı açması istenir.
 *    Bayat ayeti göstermek daha kötü olurdu: kullanıcı her gün aynı ayeti
 *    görüp aracın bozuk olduğunu düşünürdü.
 *
 * Yenile düğmesi uygulamayı açmadan çalışır: uygulama önceden küçük bir
 * ayet havuzu yazar, araç bu havuzda sırayla döner.
 */
class DailyAyahWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        manager: AppWidgetManager,
        widgetIds: IntArray,
    ) {
        widgetIds.forEach { render(context, manager, it) }
    }

    /**
     * İlk araç eklendiğinde gün dönümü alarmı kurulur.
     *
     * Üç araç da aynı alarmı kurar; alarm tek bir PendingIntent üzerinden
     * tanımlı olduğu için ikinci kurulum birincinin üstüne yazar, mükerrer
     * alarm oluşmaz.
     */
    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        WidgetMidnightRefresh.schedule(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)

        if (intent.action != ACTION_REFRESH) return

        val widgetId = intent.getIntExtra(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        )
        if (widgetId == AppWidgetManager.INVALID_APPWIDGET_ID) return

        advanceOffset(context)
        render(context, AppWidgetManager.getInstance(context), widgetId)
    }

    /**
     * Yenile kaymasını bir ilerletir.
     *
     * Kayma günle birlikte saklanır: gün değiştiğinde sıfırlanır, böylece
     * kullanıcı ertesi gün araca baktığında kaldığı yerden değil, o günün
     * ayetinden başlar.
     */
    private fun advanceOffset(context: Context) {
        val prefs = context.widgetPrefs()
        val today = todayDayNumber()
        val span = refreshSpan(prefs, today)
        if (span <= 1) return
        val storedDay = prefs.longOrNull(WidgetKeys.REFRESH_OFFSET_DAY)
        val current = if (storedDay == today) {
            prefs.intOrNull(WidgetKeys.REFRESH_OFFSET) ?: 0
        } else {
            0
        }
        prefs.edit()
            .putInt(WidgetKeys.REFRESH_OFFSET, (current + 1) % span)
            .putLong(WidgetKeys.REFRESH_OFFSET_DAY, today)
            .apply()
    }

    /**
     * Yenile düğmesinin dolaşabileceği ayet sayısı: bugünün ayetinden
     * havuzun sonuna kadar. Geçmiş günlerin ayetlerine geri sarılmaz.
     */
    private fun refreshSpan(prefs: SharedPreferences, today: Long): Int {
        val index = prefs.todayPoolIndex(today)
        if (index < 0) return 0
        val count = prefs.intOrNull(WidgetKeys.DAILY_AYAH_POOL_COUNT) ?: 0
        return count - index
    }

    private fun render(
        context: Context,
        manager: AppWidgetManager,
        widgetId: Int,
    ) {
        val prefs = context.widgetPrefs()
        val today = todayDayNumber()
        val span = refreshSpan(prefs, today)
        val offset = if (prefs.longOrNull(WidgetKeys.REFRESH_OFFSET_DAY) == today) {
            prefs.intOrNull(WidgetKeys.REFRESH_OFFSET) ?: 0
        } else {
            0
        }

        // Havuzda bugünün ayeti varsa uygulama bugün açılmamış olsa da
        // gösterilir; yenile kayması bugünden ileri doğru sayılır.
        val ayah = prefs.todayAyah(today, offset)

        val full = buildViews(context, R.layout.widget_daily_ayah, ayah, span, widgetId)

        // Android 12+ aracın boyuna göre düzen seçebiliyor: alçak araçta
        // Arapça ile meal birlikte sığmadığı için yalnızca meal gösterilir.
        // Eski sürümlerde tek düzen kalır; Arapça orada en fazla üç satır.
        val views = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val compact = buildViews(
                context,
                R.layout.widget_daily_ayah_compact,
                ayah,
                span,
                widgetId,
            )
            RemoteViews(
                mapOf(
                    SizeF(110f, 40f) to compact,
                    SizeF(180f, 170f) to full,
                ),
            )
        } else {
            full
        }

        manager.updateAppWidget(widgetId, views)
    }

    private fun buildViews(
        context: Context,
        layout: Int,
        ayah: TodayAyah?,
        span: Int,
        widgetId: Int,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, layout)
        val hasArabicSlot = layout == R.layout.widget_daily_ayah

        if (ayah != null) {
            views.setTextViewText(R.id.ayah_text, ayah.text)
            views.setTextViewText(R.id.ayah_reference, ayah.reference ?: "")
            views.setViewVisibility(
                R.id.ayah_reference,
                if (ayah.reference != null) View.VISIBLE else View.GONE,
            )
            if (hasArabicSlot) {
                val arabicVisibility =
                    if (ayah.arabic != null) View.VISIBLE else View.GONE
                views.setTextViewText(R.id.ayah_arabic, ayah.arabic ?: "")
                views.setViewVisibility(R.id.ayah_arabic, arabicVisibility)
                views.setViewVisibility(R.id.ayah_rule, arabicVisibility)
            }
            // Yenile yalnızca gezilecek başka ayet varken anlamlı.
            views.setViewVisibility(
                R.id.refresh,
                if (span > 1) View.VISIBLE else View.GONE,
            )
        } else {
            views.setTextViewText(
                R.id.ayah_text,
                context.getString(R.string.widget_empty),
            )
            views.setViewVisibility(R.id.ayah_reference, View.GONE)
            views.setViewVisibility(R.id.refresh, View.GONE)
            if (hasArabicSlot) {
                views.setViewVisibility(R.id.ayah_arabic, View.GONE)
                views.setViewVisibility(R.id.ayah_rule, View.GONE)
            }
        }

        // Araç gövdesine dokunmak ayete gider; veri yoksa uygulamayı açar.
        views.setOnClickPendingIntent(
            R.id.widget_root,
            WidgetLaunch.openRoute(context, ayah?.route ?: "/"),
        )

        views.setOnClickPendingIntent(
            R.id.refresh,
            WidgetLaunch.broadcast(
                context,
                DailyAyahWidgetProvider::class.java,
                ACTION_REFRESH,
                widgetId,
            ),
        )

        return views
    }

    private companion object {
        const val ACTION_REFRESH =
            "com.emirhansoylu.kuranmeal.widgets.ACTION_REFRESH_DAILY_AYAH"
    }
}
