from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('clinic', '0002_historicalstudent_face_encoding_and_more'),
    ]

    operations = [
        migrations.CreateModel(
            name='FormQuestion',
            fields=[
                ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
                ('section', models.CharField(choices=[('A', 'Demographics'), ('B', 'Lifestyle'), ('C', 'Environment'), ('D', 'History'), ('E', 'Awareness'), ('F', 'Ocular')], db_index=True, max_length=1)),
                ('label', models.CharField(max_length=255)),
                ('input_type', models.CharField(choices=[('text', 'Text'), ('number', 'Number'), ('textarea', 'Textarea'), ('boolean', 'Boolean')], max_length=20)),
                ('order', models.PositiveSmallIntegerField(default=0)),
                ('is_active', models.BooleanField(default=True)),
                ('created_at', models.DateTimeField(auto_now_add=True)),
                ('updated_at', models.DateTimeField(auto_now=True)),
            ],
            options={
                'ordering': ['section', 'order', 'id'],
            },
        ),
        migrations.AddIndex(
            model_name='formquestion',
            index=models.Index(fields=['section', 'order'], name='clinic_form_section_008133_idx'),
        ),
        migrations.AddIndex(
            model_name='formquestion',
            index=models.Index(fields=['is_active'], name='clinic_form_is_acti_855974_idx'),
        ),
    ]
