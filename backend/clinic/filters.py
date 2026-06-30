import django_filters
from .models import ClinicalVisit

class AdvancedClinicalVisitFilter(django_filters.FilterSet):
    # Student Filters
    min_age = django_filters.NumberFilter(field_name="student__age", lookup_expr='gte')
    max_age = django_filters.NumberFilter(field_name="student__age", lookup_expr='lte')
    gender = django_filters.CharFilter(field_name="student__gender", lookup_expr='iexact')
    parental_myopia = django_filters.CharFilter(field_name="student__parental_myopia", lookup_expr='icontains')
    
    # Lifestyle Filters
    screen_time = django_filters.CharFilter(field_name="lifestylebehavior__screen_time", lookup_expr='icontains')
    outdoor_duration = django_filters.CharFilter(field_name="lifestylebehavior__outdoor_duration", lookup_expr='icontains')
    near_work_hours = django_filters.CharFilter(field_name="lifestylebehavior__near_work_hours", lookup_expr='icontains')
    
    # Date Filters
    from_date = django_filters.DateFilter(field_name="visit_date", lookup_expr='gte')
    to_date = django_filters.DateFilter(field_name="visit_date", lookup_expr='lte')

    class Meta:
        model = ClinicalVisit
        fields = [
            'visit_type', 'status'
        ]
